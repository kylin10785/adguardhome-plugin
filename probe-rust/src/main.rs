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

fn main() {
    let args: Vec<String> = env::args().collect();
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
        eprintln!("usage: agh-probe <port> <domain> | agh-probe wizard <web_port> <dns_port> | agh-probe query <host> <port> <domain>");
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
}
