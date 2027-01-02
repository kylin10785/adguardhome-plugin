use std::env;
use std::io::{Read, Write};
use std::net::{TcpStream, UdpSocket};
use std::process::exit;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

fn build_query(domain: &str) -> Vec<u8> {
    let mut q = Vec::with_capacity(64);
    let id = (SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0)
        & 0xffff) as u16;
    q.extend_from_slice(&id.to_be_bytes());
    q.extend_from_slice(&0x0100u16.to_be_bytes()); // RD
    q.extend_from_slice(&1u16.to_be_bytes()); // QDCOUNT
    q.extend_from_slice(&[0, 0, 0, 0, 0, 0]); // ANCOUNT/NSCOUNT/ARCOUNT
    for label in domain.split('.') {
        q.push(label.len() as u8);
        q.extend_from_slice(label.as_bytes());
    }
    q.push(0);
    q.extend_from_slice(&1u16.to_be_bytes()); // A
    q.extend_from_slice(&1u16.to_be_bytes()); // IN
    q
}

fn skip_name(msg: &[u8], mut off: usize) -> Option<usize> {
    loop {
        let l = *msg.get(off)? as usize;
        if l == 0 {
            return Some(off + 1);
        }
        if l & 0xc0 == 0xc0 {
            return Some(off + 2);
        }
        off += 1 + l;
    }
}

fn be16(msg: &[u8], off: usize) -> u16 {
    u16::from_be_bytes([msg[off], msg[off + 1]])
}

// 自动走完 AGH 首次初始化向导：生成随机管理员密码，POST /control/install/configure
// 用法: agh-probe wizard <web_port> <dns_port>，成功时 stdout 打印生成的密码
fn gen_password() -> String {
    const CHARS: &[u8] = b"ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789";
    let mut buf = [0u8; 12];
    if let Ok(mut f) = std::fs::File::open("/dev/urandom") {
        let _ = f.read_exact(&mut buf);
    } else {
        let n = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        for (i, b) in buf.iter_mut().enumerate() {
            *b = (n >> (i % 16 * 8)) as u8;
        }
    }
    buf.iter()
        .map(|b| CHARS[(*b as usize) % CHARS.len()] as char)
        .collect()
}

fn wizard(web_port: u16, dns_port: u16) -> i32 {
    let password = gen_password();
    let body = format!(
        "{{\"username\":\"admin\",\"password\":\"{}\",\"web\":{{\"ip\":\"0.0.0.0\",\"port\":{}}},\"dns\":{{\"ip\":\"0.0.0.0\",\"port\":{}}}}}",
        password, web_port, dns_port
    );
    let req = format!(
        "POST /control/install/configure HTTP/1.1\r\nHost: 127.0.0.1:{}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
        web_port,
        body.len(),
        body
    );
    // 向导进程刚启动时端口未就绪，最多重试约 60 秒
    for _ in 0..60 {
        if let Ok(mut stream) =
            TcpStream::connect_timeout(&std::net::SocketAddr::from(([127, 0, 0, 1], web_port)), Duration::from_secs(2))
        {
            let _ = stream.set_read_timeout(Some(Duration::from_secs(5)));
            let _ = stream.set_write_timeout(Some(Duration::from_secs(5)));
            if stream.write_all(req.as_bytes()).is_ok() {
                let mut resp = String::new();
                let _ = stream.read_to_string(&mut resp);
                if resp.starts_with("HTTP/1.1 200") || resp.starts_with("HTTP/1.0 200") {
                    println!("{}", password);
                    return 0;
                }
                // 已配置过（非向导模式）等情况直接失败，不重试
                if resp.starts_with("HTTP/") {
                    eprintln!("configure rejected: {}", resp.lines().next().unwrap_or(""));
                    return 1;
                }
            }
        }
        std::thread::sleep(Duration::from_secs(1));
    }
    eprintln!("wizard timeout");
    1
}

fn b64_decode(s: &str) -> Option<Vec<u8>> {
    fn val(c: u8) -> Option<u32> {
        match c {
            b'A'..=b'Z' => Some((c - b'A') as u32),
            b'a'..=b'z' => Some((c - b'a' + 26) as u32),
            b'0'..=b'9' => Some((c - b'0' + 52) as u32),
            b'+' => Some(62),
            b'/' => Some(63),
            _ => None,
        }
    }
    let bytes: Vec<u8> = s.bytes().filter(|b| !b.is_ascii_whitespace()).collect();
    let mut out = Vec::new();
    for chunk in bytes.chunks(4) {
        if chunk.len() < 2 {
            return None;
        }
        let mut n: u32 = 0;
        let mut pad = 0;
        for i in 0..4 {
            n <<= 6;
            if i < chunk.len() && chunk[i] != b'=' {
                n |= val(chunk[i])?;
            } else {
                pad += 1;
            }
        }
        out.push((n >> 16) as u8);
        if pad < 2 {
            out.push((n >> 8) as u8);
        }
        if pad < 1 {
            out.push(n as u8);
        }
    }
    Some(out)
}

// ---- 本机 HTTP 客户端（替代 curl 调 AGH API，博通梅林固件无 curl）----
// 用法: agh-probe http <port> <GET|POST> <path> <timeout_secs>
// stdin: 第一行 user:password（可空行=无认证），其余为请求体（POST JSON）
// stdout: 第一行 HTTP 状态码，其余为响应体原文
// 退出码: 0=拿到 HTTP 响应（任意状态码） 1=网络/解析失败 2=参数错误
fn b64_encode(data: &[u8]) -> String {
    const T: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity((data.len() + 2) / 3 * 4);
    for chunk in data.chunks(3) {
        let b = [chunk[0], *chunk.get(1).unwrap_or(&0), *chunk.get(2).unwrap_or(&0)];
        out.push(T[(b[0] >> 2) as usize] as char);
        out.push(T[(((b[0] & 3) << 4) | (b[1] >> 4)) as usize] as char);
        out.push(if chunk.len() > 1 { T[(((b[1] & 15) << 2) | (b[2] >> 6)) as usize] as char } else { '=' });
        out.push(if chunk.len() > 2 { T[(b[2] & 63) as usize] as char } else { '=' });
    }
    out
}

fn decode_chunked(data: &[u8]) -> Option<Vec<u8>> {
    let mut out = Vec::new();
    let mut pos = 0usize;
    loop {
        // chunk-size 行（可带 ;扩展）
        let line_end = data[pos..].windows(2).position(|w| w == b"\r\n")? + pos;
        let size_str = std::str::from_utf8(&data[pos..line_end]).ok()?;
        let size = usize::from_str_radix(size_str.split(';').next()?.trim(), 16).ok()?;
        pos = line_end + 2;
        if size == 0 {
            return Some(out);
        }
        if pos + size + 2 > data.len() {
            return None;
        }
        out.extend_from_slice(&data[pos..pos + size]);
        pos += size;
        if &data[pos..pos + 2] != b"\r\n" {
            return None;
        }
        pos += 2;
        if out.len() > 32 * 1024 * 1024 {
            return None;
        }
    }
}

// 返回 (状态码, 响应体, 是否已收完整)
fn parse_http_response(raw: &[u8]) -> Option<(u16, Vec<u8>, bool)> {
    let hdr_end = raw.windows(4).position(|w| w == b"\r\n\r\n")?;
    let head = std::str::from_utf8(&raw[..hdr_end]).ok()?;
    let mut lines = head.lines();
    let status: u16 = lines.next()?.split_whitespace().nth(1)?.parse().ok()?;
    let mut content_length: Option<usize> = None;
    let mut chunked = false;
    for line in lines {
        if let Some((k, v)) = line.split_once(':') {
            match k.trim().to_ascii_lowercase().as_str() {
                "content-length" => content_length = v.trim().parse().ok(),
                "transfer-encoding" => chunked = v.to_ascii_lowercase().contains("chunked"),
                _ => {}
            }
        }
    }
    let body = &raw[hdr_end + 4..];
    if chunked {
        match decode_chunked(body) {
            Some(decoded) => Some((status, decoded, true)),
            None => Some((status, Vec::new(), false)),
        }
    } else if let Some(len) = content_length {
        if body.len() >= len {
            Some((status, body[..len].to_vec(), true))
        } else {
            Some((status, body.to_vec(), false))
        }
    } else {
        // 无长度信息：靠 Connection: close 的 EOF 定界，调用方读到 EOF 后 complete
        Some((status, body.to_vec(), false))
    }
}

fn http_cmd(port: u16, method: &str, path: &str, timeout_secs: u64) -> i32 {
    if method != "GET" && method != "POST" {
        eprintln!("bad method");
        return 2;
    }
    if !path.starts_with('/') || path.len() > 2048 || path.bytes().any(|b| b <= b' ' || b == 0x7f) {
        eprintln!("bad path");
        return 2;
    }
    if !(1..=900).contains(&timeout_secs) {
        eprintln!("bad timeout");
        return 2;
    }
    let mut input = Vec::new();
    if std::io::stdin().read_to_end(&mut input).is_err() {
        return 1;
    }
    let (auth_line, body): (&[u8], &[u8]) = match input.iter().position(|b| *b == b'\n') {
        Some(i) => {
            let line = &input[..i];
            let line = if line.ends_with(b"\r") { &line[..line.len() - 1] } else { line };
            (line, &input[i + 1..])
        }
        None => (&input[..], &[]),
    };
    let deadline = Instant::now() + Duration::from_secs(timeout_secs);
    let addr = std::net::SocketAddr::from(([127, 0, 0, 1], port));
    let connect_timeout = Duration::from_secs(timeout_secs.min(5));
    let mut stream = match TcpStream::connect_timeout(&addr, connect_timeout) {
        Ok(s) => s,
        Err(e) => {
            eprintln!("connect failed: {}", e);
            return 1;
        }
    };
    let mut req = format!(
        "{} {} HTTP/1.1\r\nHost: 127.0.0.1:{}\r\nAccept: application/json\r\nConnection: close\r\n",
        method, path, port
    );
    if !auth_line.is_empty() {
        req.push_str(&format!("Authorization: Basic {}\r\n", b64_encode(auth_line)));
    }
    if method == "POST" {
        req.push_str(&format!(
            "Content-Type: application/json\r\nContent-Length: {}\r\n",
            body.len()
        ));
    }
    req.push_str("\r\n");
    let remaining = deadline.saturating_duration_since(Instant::now());
    let _ = stream.set_write_timeout(Some(remaining.max(Duration::from_millis(1))));
    if stream.write_all(req.as_bytes()).is_err() || (method == "POST" && stream.write_all(body).is_err()) {
        eprintln!("write failed");
        return 1;
    }
    let mut raw: Vec<u8> = Vec::new();
    let mut buf = [0u8; 16384];
    loop {
        if let Some((_, _, true)) = parse_http_response(&raw) {
            break;
        }
        let remaining = deadline.saturating_duration_since(Instant::now());
        if remaining.is_zero() {
            eprintln!("timeout");
            return 1;
        }
        let _ = stream.set_read_timeout(Some(remaining));
        match stream.read(&mut buf) {
            Ok(0) => break, // EOF
            Ok(n) => {
                raw.extend_from_slice(&buf[..n]);
                if raw.len() > 32 * 1024 * 1024 {
                    eprintln!("response too large");
                    return 1;
                }
            }
            Err(e) => {
                // 已收完整响应时读超时/重置不算失败
                if matches!(parse_http_response(&raw), Some((_, _, true))) {
                    break;
                }
                eprintln!("read failed: {}", e);
                return 1;
            }
        }
    }
    match parse_http_response(&raw) {
        Some((status, resp_body, _)) => {
            let stdout = std::io::stdout();
            let mut lock = stdout.lock();
            let _ = writeln!(lock, "{}", status);
            let _ = lock.write_all(&resp_body);
            let _ = lock.flush();
            0
        }
        None => {
            eprintln!("bad response");
            1
        }
    }
}

fn b64_cmd(decode: bool) -> i32 {
    let mut input = Vec::new();
    if std::io::stdin().read_to_end(&mut input).is_err() {
        return 1;
    }
    let stdout = std::io::stdout();
    let mut lock = stdout.lock();
    if decode {
        let text = String::from_utf8_lossy(&input);
        match b64_decode(text.trim()) {
            Some(bytes) => {
                let _ = lock.write_all(&bytes);
                let _ = lock.flush();
                0
            }
            None => 1,
        }
    } else {
        let _ = writeln!(lock, "{}", b64_encode(&input));
        let _ = lock.flush();
        0
    }
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() >= 2 && args[1] == "http" {
        if args.len() != 6 {
            eprintln!("usage: agh-probe http <port> <GET|POST> <path> <timeout_secs>");
            exit(2);
        }
        let port: u16 = match args[2].parse() {
            Ok(p) if p >= 1 => p,
            _ => { eprintln!("bad port"); exit(2); }
        };
        let timeout: u64 = match args[5].parse() {
            Ok(t) => t,
            _ => { eprintln!("bad timeout"); exit(2); }
        };
        exit(http_cmd(port, &args[3], &args[4], timeout));
    }
    if args.len() == 2 && (args[1] == "b64" || args[1] == "b64d") {
        exit(b64_cmd(args[1] == "b64d"));
    }
    if args.len() == 2 && (args[1] == "hashpw" || args[1] == "hashpw64") {
        // 从 stdin 读新密码（避免出现在进程列表），输出 bcrypt 哈希（$2a$ 前缀，AGH 认）
        let mut pw = String::new();
        if std::io::stdin().read_to_string(&mut pw).is_err() {
            exit(1);
        }
        let pw = pw.trim_end_matches(['\n', '\r']);
        let pw_owned;
        let pw = if args[1] == "hashpw64" {
            match b64_decode(pw) {
                Some(v) => {
                    pw_owned = String::from_utf8_lossy(&v).into_owned();
                    &pw_owned
                }
                None => exit(1),
            }
        } else {
            pw
        };
        if pw.chars().count() < 8 {
            eprintln!("password too short");
            exit(2);
        }
        match bcrypt::hash(pw, 10) {
            Ok(h) => {
                println!("{}", h.replacen("$2b$", "$2a$", 1));
            }
            Err(_) => exit(1),
        }
        return;
    }
    if args.len() == 4 && args[1] == "wizard" {
        let web: u16 = args[2].parse().unwrap_or(0);
        let dns: u16 = args[3].parse().unwrap_or(0);
        if web == 0 || dns == 0 {
            eprintln!("bad port");
            exit(2);
        }
        exit(wizard(web, dns));
    }
    if args.len() == 5 && args[1] == "query" {
        // agh-probe query <host> <port> <domain>：向上游发 UDP DNS 查询测通断与延迟
        let port: u16 = match args[3].parse() {
            Ok(p) if p >= 1 => p,
            _ => {
                eprintln!("bad port");
                exit(2);
            }
        };
        let domain = args[4].strip_suffix('.').unwrap_or(&args[4]);
        let bind = if args[2].contains(':') { "[::]:0" } else { "0.0.0.0:0" };
        let sock = match UdpSocket::bind(bind) {
            Ok(s) => s,
            Err(_) => exit(1),
        };
        if sock.connect((args[2].as_str(), port)).is_err() {
            exit(1);
        }
        let _ = sock.set_read_timeout(Some(Duration::from_secs(3)));
        let t0 = Instant::now();
        if sock.send(&build_query(domain)).is_err() {
            exit(1);
        }
        let mut buf = [0u8; 4096];
        let n = match sock.recv(&mut buf) {
            Ok(n) if n >= 12 => n,
            _ => exit(1),
        };
        let ms = t0.elapsed().as_millis().max(1);
        let (ancount, rcode, addr) = parse_response(&buf[..n]);
        println!("ancount={} rcode={} addr={} ms={}", ancount, rcode, addr, ms);
        return;
    }
    if args.len() != 3 {
        eprintln!("usage: agh-probe <port> <domain> | agh-probe wizard <web_port> <dns_port> | agh-probe query <host> <port> <domain> | agh-probe http <port> <GET|POST> <path> <timeout_secs> | agh-probe b64|b64d");
        exit(2);
    }
    let port: i64 = match args[1].parse() {
        Ok(p) if (1..=65535).contains(&p) => p,
        _ => {
            eprintln!("bad port");
            exit(2);
        }
    };
    let domain = args[2].strip_suffix('.').unwrap_or(&args[2]);
    let sock = match UdpSocket::bind("0.0.0.0:0") {
        Ok(s) => s,
        Err(_) => exit(1),
    };
    if sock.connect(("127.0.0.1", port as u16)).is_err() {
        exit(1);
    }
    let _ = sock.set_read_timeout(Some(Duration::from_secs(3)));
    if sock.send(&build_query(domain)).is_err() {
        exit(1);
    }
    let mut buf = [0u8; 4096];
    let n = match sock.recv(&mut buf) {
        Ok(n) if n >= 12 => n,
        _ => exit(1),
    };
    let (ancount, rcode, addr) = parse_response(&buf[..n]);
    println!("ancount={} rcode={} addr={}", ancount, rcode, addr);
}

fn parse_response(msg: &[u8]) -> (usize, u16, String) {
    let rcode = be16(msg, 2) & 0x000f;
    let ancount = be16(msg, 6) as usize;
    let qdcount = be16(msg, 4) as usize;
    let mut off = 12usize;
    let mut ok = true;
    for _ in 0..qdcount {
        match skip_name(msg, off) {
            Some(o) => off = o + 4,
            None => {
                ok = false;
                break;
            }
        }
    }
    let mut addr = String::from("-");
    for _ in 0..ancount {
        if !ok {
            break;
        }
        match skip_name(msg, off) {
            Some(o) => off = o,
            None => break,
        }
        if off + 10 > msg.len() {
            break;
        }
        let rtype = be16(msg, off);
        let rdlen = be16(msg, off + 8) as usize;
        off += 10;
        if off + rdlen > msg.len() {
            break;
        }
        if rtype == 1 && rdlen == 4 {
            addr = format!("{}.{}.{}.{}", msg[off], msg[off + 1], msg[off + 2], msg[off + 3]);
        }
        off += rdlen;
    }
    (ancount, rcode, addr)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn canned(rcode: u16, answers: &[[u8; 4]]) -> Vec<u8> {
        let mut m = vec![0x12, 0x34];
        m.extend_from_slice(&(0x8180 | rcode).to_be_bytes());
        m.extend_from_slice(&1u16.to_be_bytes());
        m.extend_from_slice(&(answers.len() as u16).to_be_bytes());
        m.extend_from_slice(&[0, 0, 0, 0]);
        m.extend_from_slice(&[3, b'w', b'w', b'w', 5, b'b', b'a', b'i', b'd', b'u', 3, b'c', b'o', b'm', 0]);
        m.extend_from_slice(&[0, 1, 0, 1]);
        for ip in answers {
            m.extend_from_slice(&[0xc0, 0x0c, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4]);
            m.extend_from_slice(ip);
        }
        m
    }

    #[test]
    fn normal() {
        assert_eq!(parse_response(&canned(0, &[[1, 2, 3, 4]])), (1, 0, "1.2.3.4".to_string()));
    }
    #[test]
    fn blocked() {
        assert_eq!(parse_response(&canned(0, &[[0, 0, 0, 0]])), (1, 0, "0.0.0.0".to_string()));
    }
    #[test]
    fn nxdomain() {
        assert_eq!(parse_response(&canned(3, &[])), (0, 3, "-".to_string()));
    }
    #[test]
    fn last_a_wins() {
        assert_eq!(parse_response(&canned(0, &[[1, 1, 1, 1], [2, 2, 2, 2]])), (2, 0, "2.2.2.2".to_string()));
    }

    #[test]
    fn b64_roundtrip() {
        assert_eq!(b64_encode(b"agh_stats:secret"), "YWdoX3N0YXRzOnNlY3JldA==");
        assert_eq!(b64_encode(b"a"), "YQ==");
        assert_eq!(b64_encode(b"ab"), "YWI=");
        assert_eq!(b64_decode(&b64_encode("中文abc".as_bytes())).unwrap(), "中文abc".as_bytes());
    }
    #[test]
    fn http_content_length() {
        let raw = b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 7\r\n\r\n{\"a\":1}EXTRA";
        assert_eq!(parse_http_response(raw), Some((200, b"{\"a\":1}".to_vec(), true)));
    }
    #[test]
    fn http_chunked() {
        let raw = b"HTTP/1.1 401 Unauthorized\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n6;ext=1\r\n world\r\n0\r\n\r\n";
        assert_eq!(parse_http_response(raw), Some((401, b"hello world".to_vec(), true)));
    }
    #[test]
    fn http_incomplete() {
        let raw = b"HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\nshort";
        let (_, _, complete) = parse_http_response(raw).unwrap();
        assert!(!complete);
        assert_eq!(parse_http_response(b"garbage"), None);
    }
}
