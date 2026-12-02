"""Makes the CPU load jump: random bursts of 1 to 8 busy processes. Usage: load.py SECONDS"""
import random
import subprocess
import sys
import time

end = time.time() + float(sys.argv[1])
time.sleep(3)
while time.time() < end:
    workers = [subprocess.Popen(["yes"], stdout=subprocess.DEVNULL) for _ in range(random.randint(1, 8))]
    time.sleep(random.uniform(0.7, 3.0))
    for worker in workers:
        worker.kill()
    time.sleep(random.uniform(0.5, 2.0))
