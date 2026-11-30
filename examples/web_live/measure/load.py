"""Opens N pages of the load app, each with its event stream, then times the
pushes: for each stamp the server pushes, how long until each page has it.
Samples the server's resident memory along the way.

Usage: python3 -I load.py PORT N PUSHES SERVER_PID
"""
import asyncio, json, re, resource, statistics, subprocess, sys, time

port, count, pushes, server_pid = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
soft, hard = resource.getrlimit(resource.RLIMIT_NOFILE)
resource.setrlimit(resource.RLIMIT_NOFILE, (min(hard, 4 * count + 1024), hard))
received = {}
opened = 0
failures = []


def rss_mb():
    out = subprocess.run(["ps", "-o", "rss=", "-p", server_pid], capture_output=True, text=True).stdout.strip()
    return round(int(out) / 1024, 1) if out else None


snapshots = []
started_at = time.time()


def note_failure(e):
    if True:
        failures.append(f"{round(time.time() - started_at, 1)} s: {e!r}")
        if len(snapshots) < 1:
            states = subprocess.run(["netstat", "-an", "-p", "tcp"], capture_output=True, text=True).stdout.split("\n")
            counts = {}
            for l in states:
                if f".{port} " in l or f".{port}\t" in l:
                    st = l.split()[-1]
                    counts[st] = counts.get(st, 0) + 1
            files = subprocess.run(["lsof", "-p", server_pid], capture_output=True, text=True).stdout.count("TCP")
            snapshots.append({"opened": opened, "tcp states on the port": counts, "server tcp files": files})


async def read_page(reader):
    head = (await reader.readuntil(b"\r\n\r\n")).decode()
    length = int(re.search(r"content-length: (\d+)", head, re.I).group(1))
    return (await reader.readexactly(length)).decode()


async def page_opener(jobs):
    """Fetches pages over one kept-alive connection (so no connection is left in
    TIME_WAIT), and opens each page's stream on a connection of its own."""
    global opened
    page_reader, page_writer = await asyncio.open_connection("127.0.0.1", port)
    streams = []
    writers = []
    while jobs:
        jobs.pop()
        try:
            page_writer.write(b"GET / HTTP/1.1\r\nhost: x\r\n\r\n")
            await page_writer.drain()
            page = await read_page(page_reader)
            session = re.search(r"/_strata/events/([0-9-]+)", page).group(1)
            reader, writer = await asyncio.open_connection("127.0.0.1", port)
            writer.write(f"GET /_strata/events/{session} HTTP/1.1\r\nhost: x\r\n\r\n".encode())
            await writer.drain()
            await reader.readuntil(b"\r\n\r\n")
            opened += 1
            writers.append(writer)
            streams.append(asyncio.create_task(listen(reader)))
        except Exception as e:
            note_failure(e)
    await asyncio.gather(*streams)


async def listen(reader):
    while True:
        line = await reader.readline()
        if not line:
            failures.append("stream closed")
            return
        m = re.search(rb"stamp (\d+)", line)
        if m:
            now = time.time_ns()
            received.setdefault(int(m.group(1)), []).append(now)


async def main():
    before = rss_mb()
    start = time.time()
    jobs = [True] * count
    tasks = [asyncio.create_task(page_opener(jobs)) for _ in range(100)]
    while opened < count:
        await asyncio.sleep(0.5)
        if time.time() - start > 120:
            break
        if opened + len(failures) >= count:
            break
    errors = [repr(t.exception()) for t in tasks if t.done() and t.exception()]
    open_seconds = round(time.time() - start, 1)
    files = subprocess.run(["lsof", "-p", server_pid], capture_output=True, text=True).stdout.splitlines()
    server_files = {"total": len(files), "tcp": sum("TCP" in f for f in files),
                    "listen backlog full?": subprocess.run(["netstat", "-Lan", "-p", "tcp"], capture_output=True, text=True).stdout.count(f".{port} ")}
    backlog = [l for l in subprocess.run(["netstat", "-Lan", "-p", "tcp"], capture_output=True, text=True).stdout.splitlines() if f".{port}" in l]
    opened_rss = rss_mb()
    received.clear()
    seen = 0
    deadline = time.time() + 60 + pushes * 30
    while seen < pushes and time.time() < deadline:
        await asyncio.sleep(0.5)
        complete = [s for s, times in received.items() if len(times) >= opened]
        seen = len(complete)
    results = []
    for stamp, times in sorted(received.items()):
        lat = sorted((t - stamp) / 1e6 for t in times)
        results.append({
            "pages reached": len(lat),
            "first ms": round(lat[0], 1),
            "median ms": round(statistics.median(lat), 1),
            "all reached ms": round(lat[-1], 1),
        })
    print(json.dumps({
        "pages": count, "opened": opened, "seconds to open": open_seconds,
        "server rss MB before": before, "server rss MB with pages open": opened_rss,
        "server rss MB after pushes": rss_mb(), "pushes": results[:pushes + 1],
        "errors": errors[:2], "error count": len(errors), "server files": server_files, "listen queue": backlog, "failures": failures[:3], "failure count": len(failures), "at first failure": snapshots,
    }, indent=1))
    for t in tasks:
        t.cancel()

asyncio.run(main())
