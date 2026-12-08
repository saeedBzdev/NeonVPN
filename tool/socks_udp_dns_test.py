# Emulates what tun2socks does with phone traffic: SOCKS5 UDP ASSOCIATE + a DNS query to 1.1.1.1:53,
# and a SOCKS5 CONNECT to a raw IP (tun2socks never sends domains).  usage: socks_udp_dns_test.py [port]
import socket, struct, sys, time, random
port = int(sys.argv[1]) if len(sys.argv) > 1 else 10808

def greet(s):
    s.sendall(b'\x05\x01\x00'); assert s.recv(2) == b'\x05\x00'

def read_reply(s):
    h = s.recv(4); atyp = h[3]
    if atyp == 1: addr = socket.inet_ntoa(s.recv(4))
    elif atyp == 4: addr = socket.inet_ntop(socket.AF_INET6, s.recv(16))
    else: addr = s.recv(s.recv(1)[0]).decode()
    p = struct.unpack('>H', s.recv(2))[0]
    return h[1], addr, p

def dns_query(name, qtype=1):
    tid = random.randint(0, 65535)
    q = struct.pack('>HHHHHH', tid, 0x0100, 1, 0, 0, 0)
    for part in name.split('.'): q += bytes([len(part)]) + part.encode()
    return tid, q + b'\x00' + struct.pack('>HH', qtype, 1)

def udp_dns(client_addr=('0.0.0.0', 0)):
    t = socket.create_connection(('127.0.0.1', port), 5); greet(t)
    t.sendall(b'\x05\x03\x00\x01' + socket.inet_aton(client_addr[0]) + struct.pack('>H', client_addr[1]))
    rep, baddr, bport = read_reply(t)
    print(' UDP ASSOCIATE reply', rep, baddr, bport)
    if baddr in ('0.0.0.0', '::'): baddr = '127.0.0.1'
    u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.settimeout(8)
    tid, q = dns_query('www.google.com')
    hdr = b'\x00\x00\x00\x01' + socket.inet_aton('1.1.1.1') + struct.pack('>H', 53)
    t0 = time.time(); u.sendto(hdr + q, (baddr, bport))
    try:
        data, _ = u.recvfrom(4096)
        body = data[10:]
        an = struct.unpack('>H', body[6:8])[0]
        print(f' DNS reply ok: {an} answers, tid match {struct.unpack(">H", body[:2])[0]==tid}, {int((time.time()-t0)*1000)} ms')
        return True
    except Exception as e:
        print(' DNS via UDP FAILED:', e); return False
    finally:
        t.close()

def tcp_ip(ip='1.1.1.1', p=80):
    s = socket.create_connection(('127.0.0.1', port), 5); greet(s); s.settimeout(10)
    s.sendall(b'\x05\x01\x00\x01' + socket.inet_aton(ip) + struct.pack('>H', p))
    rep = read_reply(s); 
    s.sendall(b'GET /cdn-cgi/trace HTTP/1.1\r\nHost: 1.1.1.1\r\nConnection: close\r\n\r\n')
    try:
        print(' TCP CONNECT', ip, rep[0], '->', s.recv(64).split(b'\r\n')[0])
    except Exception as e:
        print(' TCP CONNECT FAILED', e)

print('udp dns:'); udp_dns()
print('tcp to raw ip:'); tcp_ip()
