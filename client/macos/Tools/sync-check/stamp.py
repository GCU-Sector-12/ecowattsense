"""Reads the powermetrics plist stream on stdin. Writes one CSV line per sample with the arrival time."""
import plistlib
import sys
import time

print("recv_epoch,elapsed_ns,cpu_mj,gpu_mj,ane_mj,plist_timestamp", flush=True)
buffer = b""
while True:
    data = sys.stdin.buffer.read1(65536)
    if not data:
        break
    buffer += data
    while b"</plist>" in buffer:
        end = buffer.index(b"</plist>") + len(b"</plist>")
        chunk, buffer = buffer[:end], buffer[end:]
        arrived = time.time()
        sample = plistlib.loads(chunk.strip(b"\x00\n "))
        processor = sample["processor"]
        print(
            f"{arrived:.3f},{sample['elapsed_ns']},{processor['cpu_energy']},"
            f"{sample.get('gpu', {}).get('gpu_energy', 0)},{processor.get('ane_energy', 0)},{sample['timestamp']}",
            flush=True,
        )
