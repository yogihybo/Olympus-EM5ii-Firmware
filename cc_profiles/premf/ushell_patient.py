# ushell_patient.py: cc_profiles/ushell.py with 15 tries per memload and 2 s between them (the camera's card is slow
# to answer the first big memload after power-on). Same checks and one connection; scratch only.
import sys, time, importlib.util
spec = importlib.util.spec_from_file_location("ushell", sys.argv.pop(1)); u = importlib.util.module_from_spec(spec); spec.loader.exec_module(u)
orig_sleep = time.sleep
def send_with_retry(sock, cmd, wait, idle, retries=15):
    resp = u.send_cmd(sock, cmd, wait, idle)
    if cmd.startswith(("file memload ", "file memdump ")) and "status = 0x0000" not in resp:
        for attempt in range(2, retries + 1):
            print(f"[retrying #{attempt}: {cmd}]", flush=True); orig_sleep(2.0)
            resp = u.send_cmd(sock, cmd, wait, idle)
            if "status = 0x0000" in resp: break
        else:
            raise SystemExit(f"ABORT: file memload failed after {retries} attempts: {cmd!r}")
    return resp
u.send_with_retry = send_with_retry
sys.exit(u.main())
