"""Posts N keystrokes (the title field's `on_input`) to one page of the todos app over one kept-alive local
connection and times each round trip (the post, `update`, `view`, the patch).

Usage: python3 -I latency.py PORT N
"""
import json, re, socket, statistics, sys, time

port, count = int(sys.argv[1]), int(sys.argv[2])
sock = socket.create_connection(("127.0.0.1", port))
sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
buffer = b""


def response():
    global buffer
    while b"\r\n\r\n" not in buffer:
        buffer += sock.recv(65536)
    head, buffer = buffer.split(b"\r\n\r\n", 1)
    length = int(re.search(rb"content-length: (\d+)", head, re.I).group(1))
    while len(buffer) < length:
        buffer += sock.recv(65536)
    body, buffer = buffer[:length], buffer[length:]
    return body.decode()


sock.sendall(b"GET / HTTP/1.1\r\nhost: x\r\n\r\n")
page = response()
session = re.search(r"/_strata/events/([0-9-]+)", page).group(1)
title_handler = re.search(r'data-bind:field(\d+)', page).group(1)
times, sizes = [], []
for i in range(count):
    handler = title_handler
    body = json.dumps({f"field{title_handler}": "x" * (1 + i % 2)}).encode()
    request = (f"POST /_strata/message/{session}/{handler} HTTP/1.1\r\nhost: x\r\n"
               f"content-type: application/json\r\ncontent-length: {len(body)}\r\n\r\n").encode() + body
    t0 = time.perf_counter()
    sock.sendall(request)
    patch = response()
    times.append((time.perf_counter() - t0) * 1000)
    sizes.append(len(patch))
times.sort()
print(json.dumps({"messages": count, "median ms": round(statistics.median(times), 3),
                  "p90 ms": round(times[int(0.9 * count)], 3), "min ms": round(times[0], 3),
                  "patch bytes": statistics.median(sizes)}, indent=1))
