use std::env;
use std::net::UdpSocket;
use std::process::exit;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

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

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() != 3 {
        eprintln!("usage: agh-probe <port> <domain>");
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
