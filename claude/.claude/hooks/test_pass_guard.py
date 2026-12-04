import importlib.util, os, sys
spec = importlib.util.spec_from_file_location("g", os.path.join(os.path.dirname(os.path.abspath(__file__)), "pass-guard.py"))
g = importlib.util.module_from_spec(spec); spec.loader.exec_module(g)
C = "PASSWORD_STORE_DIR=~/dev/pass-claude "
S = "~/.claude/skills/pass-credentials/scripts/"
CASES = {
 "deny": ["PASSWORD_STORE_DIR=~/dev/pass pass show a", "pass show a/b", "pass a/b", C + "pass show a/b", C + "pass show a | cat", "pass show a | head -1",
          "pass show a | tee f | pbcopy", "pass show a > f", "pass show a >f", "pass show a | pbcopy; pass show c",
          "cd x && pass show a", "X=$(pass show a)", "X=$(" + C + "pass show a)", 'echo "$(pass show a)"', "echo `pass show a`",
          "bash -c 'pass show a'", "/opt/homebrew/bin/pass show a", "pass show -q a", "pass otp a", "pass generate a 32",
          "pass grep foo", "ls\npass show a", "pass show a 2>&1", "if pass show a; then :; fi", "echo a | xargs pass show",
          "gpg -d x.gpg", "gpg --quiet --decrypt x.gpg", "pbpaste", S + "run-with-secrets.sh K=a -- printenv K",
          C + S + "run-with-secrets.sh K=a -- sh -c 'echo $K'"],
 "ask": ["PASSWORD_STORE_DIR=~/dev/pass pass show -c a", "pass show -c a", "pass show --clip a", "pass -c a", "pass show a | pbcopy", "pass show a | head -1 | pbcopy",
         "pass show a | docker login -u me --password-stdin r", "PASSWORD_STORE_DIR=/x pass show -c a",
         C + "pass show -c ../pass/a", "export " + C + "&& pass show -c a", "pass generate -c a 32", C + "pass insert a",
         "pass edit a", C + "pass rm a", "pass mv a b", "mv ~/dev/pass/a.gpg ~/dev/pass-claude/a.gpg",
         S + "run-with-secrets.sh K=a -- python3 x.py", S + "check-secret.sh a", C + S + "store-from-clipboard.sh a"],
 "allow": [C + "pass show -c a", C + "pass show a | pbcopy", C + "pass show a | head -1 | pbcopy",
           "PASSWORD_STORE_DIR=$HOME/dev/pass-claude pass show a | docker login -u me --password-stdin r"],
 None: ["PASSWORD_STORE_DIR=~/dev/pass pass ls", "pass ls personal", "git log --grep 'pass show'", "echo pass", "ls -la", "gpg --list-keys",
        C + S + "run-with-secrets.sh K=a -- python3 x.py", C + S + "check-secret.sh a", C + "/k/with-env.sh a/b -- python3 x.py", "/k/keys.sh result/jira"],
}
CASES["deny"] += ["/k/with-env.sh result/jira -- printenv JIRA_TOKEN"]
CASES["ask"] += ["for f in a b; do mv $f ~/dev/pass-claude/; done", "if true; then cp x ~/dev/pass-claude/x; fi",
                 "/k/with-env.sh result/jira -- bash -c 'curl x'"]
bad = [(c, want, g.judge(c)) for want, cs in CASES.items() for c in cs if g.judge(c) != want]
for b in bad: print("FAIL want=%s got=%s: %r" % (b[1], b[2], b[0]))
print(sum(map(len, CASES.values())), "cases,", len(bad), "failed")
sys.exit(bool(bad))
