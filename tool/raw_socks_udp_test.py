# Sends one SOCKS5-UDP datagram (DNS query for www.google.com to 1.1.1.1:53) straight to UDP <port>
# WITHOUT a UDP ASSOCIATE handshake - what badvpn tun2socks does with --enable-udprelay.
import socket, struct, random, sys
port = int(sys.argv[1]) if len(sys.argv) > 1 else 10808
tid = random.randint(0, 65535)
q = struct.pack('>HHHHHH', tid, 0x0100, 1, 0, 0, 0) + b'\x03www\x06google\x03com\x00' + struct.pack('>HH', 1, 1)
u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.settimeout(6)
u.sendto(b'\x00\x00\x00\x01' + socket.inet_aton('1.1.1.1') + struct.pack('>H', 53) + q, ('127.0.0.1', port))
try:
    d, _ = u.recvfrom(4096); print(f'raw SOCKS-UDP to :{port} -> reply {len(d)} bytes')
except Exception as e:
    print(f'raw SOCKS-UDP to :{port} -> NO REPLY ({e})')
