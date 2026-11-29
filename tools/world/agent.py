"""Host side of tools/world/agentd.lua: run commands on the in-game OC
machines without the Minecraft GUI.

usage:
  python -I tools/world/agent.py robot "mc/run cycle 8"        # Billy, /home
  python -I tools/world/agent.py debug "penstate load perfect"  # Debug Card PC
  python -I tools/world/agent.py robot --tail                   # show the output log
  options: --no-wait (queue and return), --timeout SECONDS (default 3600)

Writes <home>/agent_cmd.txt, waits for agent_done.txt to change, then
prints the new part of agent_out.log. agentd must be running on that
machine (start it once from its terminal: `agentd`).
"""
import os, sys, time

SAVES = (r"C:\Users\Joseph Kan\AppData\Roaming\PrismLauncher\instances"
         r"\GT_New_Horizons_2.8.4_Java_17-25\.minecraft\saves\minecraft_slice\opencomputers")
HOMES = {
    "robot": os.path.join(SAVES, "b92dcee9-d7db-4d6f-9529-6a449bef81cc", "home"),
    "debug": os.path.join(SAVES, "54bf8083-5f90-43ed-9c43-dc2260ca6bf1", "home", "manhat"),
}


def read(path):
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            return f.read()
    except FileNotFoundError:
        return ""


def main(argv):
    if len(argv) < 2 or argv[0] not in HOMES:
        print(__doc__)
        return 2
    home = HOMES[argv[0]]
    out, done, cmd = (os.path.join(home, n) for n in ("agent_out.log", "agent_done.txt", "agent_cmd.txt"))
    if argv[1] == "--tail":
        print(read(out)[-6000:])
        return 0
    wait = "--no-wait" not in argv
    timeout = 3600
    if "--timeout" in argv:
        timeout = float(argv[argv.index("--timeout") + 1])
    command = argv[1]
    if os.path.exists(cmd):
        print("a previous command is still queued (agentd not running?):", read(cmd).strip())
        return 1
    before_done, before_len = read(done), len(read(out))
    with open(cmd, "w", encoding="utf-8", newline="\n") as f:
        f.write(command + "\n")
    print("queued on", argv[0] + ":", command)
    if not wait:
        return 0
    t0 = time.time()
    while time.time() - t0 < timeout:
        time.sleep(2)
        if read(done) != before_done:
            text = read(out)
            # mc/run empties agent_out.log past 64 KiB: then it all is new
            print(text[before_len:] if len(text) >= before_len else text)
            return 0
        if time.time() - t0 > 20 and os.path.exists(cmd):
            print("not picked up after 20 s: is agentd running on", argv[0] + "?")
            return 1
    print("timed out; output so far:")
    print(read(out)[before_len:])
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
