#!/usr/bin/env python3
"""PreToolUse hook (Bash) for `pass`:
- a read that would print a secret is denied
- a safe read from the personal store asks; from the Claude store it is silent
- any write asks
The Claude store counts only when the command itself is prefixed with
PASSWORD_STORE_DIR=~/dev/pass-claude.

A guard against mistakes, not a security boundary: scripts, aliases or plain
gpg can still decrypt.
"""
import json, os, re, shlex, sys

# Subcommands that never print a secret; left to the normal permission rules.
QUIET = {"ls", "list", "find", "search", "git", "init", "help", "version",
         "--help", "--version", "-h"}
WRITES = {"insert", "add", "edit", "generate", "rm", "remove", "delete", "mv",
          "rename", "cp", "copy"}
PRINTERS = {"printenv", "env", "echo", "printf", "set", "export", "declare", "cat"}
RANK = {None: 0, "allow": 1, "ask": 2, "deny": 3}
FILTERS = {"head", "tail", "tr", "cut"}  # allowed only between pass and a sink
SHELLS = {"sh", "bash", "zsh", "eval"}
WHY = ("This would print a secret. Use `pass show -c <entry>`, pipe into pbcopy or "
       "a --password-stdin/--with-token command, or use run-with-secrets.sh.")

def is_sink(cmd):
    name = os.path.basename(cmd[0])
    if name == "pbcopy":
        return True
    if name in ("docker", "podman") and "login" in cmd:
        return "--password-stdin" in cmd
    return name == "gh" and cmd[1:3] == ["auth", "login"] and "--with-token" in cmd

# `cat <<'X'` alone on its line, optionally into a file: the body is data the
# shell neither expands nor runs. Anything else on the line (a pipe, `;`,
# another command, an unquoted delimiter) keeps the body under inspection.
DATA_HEREDOC = re.compile(
    r"""^([ \t]*cat(?:[ \t]+>>?[ \t]*[\w./~$-]+)?[ \t]+<<[ \t]*(['"])(\w+)\2"""
    r"""(?:[ \t]+>>?[ \t]*[\w./~$-]+)?[ \t]*)\n(?:.*\n)*?\3$""", re.M)

def split(command):
    """Return a list of pipelines, each a list of argv lists."""
    lex = shlex.shlex(command.replace("\\\n", " ").replace("\n", " ; "),
                      posix=True, punctuation_chars=True)
    lex.whitespace_split = True
    lines, pipe, cmd = [], [], []
    for tok in list(lex) + [";"]:
        if tok in ("|", "|&"):
            pipe.append(cmd); cmd = []
        elif tok and set(tok) <= set(";&|()") :
            pipe.append(cmd); cmd = []
            if any(pipe): lines.append([c for c in pipe if c])
            pipe = []
        else:
            cmd.append(tok)
    return lines

def reveals(argv):
    """(index of `pass`, kind) where kind is None, 'clip' or 'stdout'."""
    for i, tok in enumerate(argv):
        if "=" in tok or os.path.basename(tok) != "pass":
            continue
        prefix = argv[:i]
        if not all("=" in p or p in ("command", "exec", "time", "env", "sudo", "nohup",
                                     "then", "do", "else", "if", "elif", "while", "until",
                                     "xargs", "!", "{") for p in prefix):
            return None
        args = argv[i + 1:]
        if not args:
            return None  # lists names
        if args[0] in QUIET:
            return None
        clip = any(a.startswith("--clip") or re.match(r"^-c\d*$", a) for a in args)
        qr = any(a.startswith("--qrcode") or re.match(r"^-q\d*$", a) for a in args)
        if args[0] in WRITES:
            if args[0] == "generate" and not clip:
                return "stdout"
            return "write"
        return "clip" if clip and not qr else "stdout"
    return None

def claude_store(argv):
    home = os.path.expanduser("~")
    for tok in argv:
        if tok.startswith("PASSWORD_STORE_DIR="):
            value = tok.split("=", 1)[1].replace("${HOME}", home).replace("$HOME", home)
            return (os.path.expanduser(value).rstrip("/") == home + "/dev/pass-claude"
                    and not any(".." in a for a in argv))
    return False

def helper(argv):
    """Verdict for the pass scripts, which decrypt internally."""
    for i, tok in enumerate(argv[:3]):
        if re.match(r"^\w+=", tok):
            continue  # `W=/k/with-env.sh` only assigns a variable, it runs nothing
        name = os.path.basename(tok)
        if name == "store-from-clipboard.sh":
            return "ask"
        if name in ("run-with-secrets.sh", "check-secret.sh", "with-env.sh"):
            if name != "check-secret.sh" and "--" in argv:
                run = argv[argv.index("--") + 1:]
                # with-env.sh is documented with `bash -c`, so that only asks
                if run and (os.path.basename(run[0]) in PRINTERS
                            or (name == "run-with-secrets.sh"
                                and os.path.basename(run[0]) in SHELLS and "-c" in run)):
                    return "deny"
            return None if claude_store(argv[:i]) else "ask"
    return None

def judge(command, depth=0):
    """'deny', 'ask', 'allow' (one silent Claude-store pipeline) or None."""
    command = DATA_HEREDOC.sub(r"\1", command)
    if not re.search(r"pass|\bgpg2?\b|\bpbpaste\b|-secrets?\.sh|with-env\.sh|store-from-clipboard", command):
        return None
    if re.search(r"(\$\(|`|<\()\s*(\w+=\S*\s+)*(\S*/)?pass\s+(?!(ls|find)\b)", command):
        return "deny"
    try:
        lines = split(command)
    except ValueError:
        return "deny" if re.search(r"\bpass\s+show\b", command) else "ask"
    worst, reads, personal = None, 0, False
    def raise_to(v):
        nonlocal worst
        if RANK[v] > RANK[worst]:
            worst = v
    for pipe in lines:
        for n, argv in enumerate(pipe):
            name = os.path.basename(argv[0])
            if name == "pbpaste" or (name in ("gpg", "gpg2") and any(
                    a == "--decrypt" or re.match(r"^-[a-z]*d[a-z]*$", a) for a in argv[1:])):
                raise_to("deny")
            bare = list(argv)
            while len(bare) > 1 and ("=" in bare[0] or bare[0] in (
                    "do", "then", "else", "{", "!", "sudo", "command", "xargs")):
                bare.pop(0)
            if os.path.basename(bare[0]) in ("mv", "cp", "ln", "rsync") \
                    and any("pass-claude" in a for a in argv):
                raise_to("ask")
            if name in SHELLS and depth < 3:
                for a in argv[1:]:
                    raise_to(judge(a, depth + 1))
            raise_to(helper(argv))
            kind = reveals(argv)
            if kind is None:
                continue
            if kind == "write":
                raise_to("ask")
                continue
            if any(">" in a for a in argv):
                raise_to("deny")
            if kind == "stdout":
                rest = pipe[n + 1:]
                if not rest or not is_sink(rest[-1]) or any(
                        os.path.basename(c[0]) not in FILTERS or any(">" in a for a in c)
                        for c in rest[:-1]):
                    raise_to("deny")
            reads += 1
            personal = personal or not claude_store(argv)
    if reads and personal:
        raise_to("ask")
    if worst is None and reads == 1 and len(lines) == 1 and reveals(lines[0][0]) \
            and not re.search(r"[<>`]|\$\(", command) \
            and all(os.path.basename(c[0]) in FILTERS or is_sink(c) for c in lines[0][1:]):
        return "allow"
    return worst

def main():
    command = ""
    try:
        command = json.load(sys.stdin).get("tool_input", {}).get("command", "")
        verdict = judge(command)
    except Exception:  # a crashing hook would let the command through
        verdict = "ask"
    if verdict:
        reason = {"deny": WHY, "ask": "reads the personal pass store or changes a store",
                  "allow": "Claude store, secret not printed"}[verdict]
        print(json.dumps({"hookSpecificOutput": {
            "hookEventName": "PreToolUse", "permissionDecision": verdict,
            "permissionDecisionReason": reason}}))

if __name__ == "__main__":
    main()
