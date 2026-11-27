## External tests of golden (ADR-GLD-0001).

import std/[unittest, os, strutils, envvars]
import golden

let root = getTempDir() / "nim_golden_test"

proc fresh(mode = gmVerify): GoldenSet =
  removeDir(root)
  createDir(root)
  newGoldenSet(root, mode)

proc put(name, content: string) =
  createDir(parentDir(root / name))
  writeFile(root / name, content)

suite "comparing with a golden file":
  # SPEC: GLD-01
  test "Given an output equal to its golden file, When compared, Then it matches and nothing is written":
    let goldens = fresh()
    put("reply.txt", "HTTP/1.1 402\r\nX: 1\r\n")
    let outcome = goldens.compare("reply.txt", "HTTP/1.1 402\r\nX: 1\r\n")
    check outcome.matched
    check not outcome.accepted
    check not fileExists(root / "reply.txt.received")

  # SPEC: GLD-01
  test "Given an output that differs from its golden file only in its line endings, When compared, Then it does not match":
    let goldens = fresh()
    put("reply.txt", "a\r\nb\r\n")
    check not goldens.compare("reply.txt", "a\nb\n").matched

  # SPEC: GLD-02
  test "Given an output whose third line differs, When compared, Then it does not match, the output is beside the golden file, the golden file is as it was, and the difference names line 3 with both lines":
    let goldens = fresh()
    put("body.json", "{\n  \"a\": 1,\n  \"amount\": \"10\"\n}\n")
    let outcome = goldens.compare("body.json", "{\n  \"a\": 1,\n  \"amount\": \"12\"\n}\n")
    check not outcome.matched
    check readFile(root / "body.json.received") == "{\n  \"a\": 1,\n  \"amount\": \"12\"\n}\n"
    check readFile(root / "body.json") == "{\n  \"a\": 1,\n  \"amount\": \"10\"\n}\n"
    check outcome.receivedPath == root / "body.json.received"
    check "line 3" in outcome.difference
    check "\"amount\": \"10\"" in outcome.difference
    check "\"amount\": \"12\"" in outcome.difference

  # SPEC: GLD-02
  test "Given lines that differ only in a carriage return, When compared, Then the difference shows it":
    let goldens = fresh()
    put("crlf.txt", "a\r\nb\n")
    let outcome = goldens.compare("crlf.txt", "a\nb\n")
    check "line 1" in outcome.difference
    check "golden: a\\r" in outcome.difference

  # SPEC: GLD-02
  test "Given an output that is its golden file with a line more, or a line less, When compared, Then the difference names the line where one of them ends":
    let goldens = fresh()
    put("list.txt", "a\nb\n")
    let longer = goldens.compare("list.txt", "a\nb\nc\n")
    check not longer.matched
    check "line 3" in longer.difference
    let shorter = goldens.compare("list.txt", "a\n")
    check "line 2" in shorter.difference

  # SPEC: GLD-02
  test "Given a golden file and an output of which one is the other with more lines after its last, When compared, Then the difference says which one ends, at which line, and how the other goes on":
    let goldens = fresh()
    put("open.txt", "a\nb")
    check goldens.compare("open.txt", "a\nb\nc").difference ==
      "line 3: the golden file ends; the output goes on with c"
    put("open.txt", "a\nb\nc")
    check goldens.compare("open.txt", "a\nb").difference ==
      "line 3: the output ends; the golden file goes on with c"

  # SPEC: GLD-02
  test "Given lines that differ in a tab and a control character, When compared, Then the difference shows both":
    let goldens = fresh()
    put("ctl.txt", "a\tb\x01c\n")
    check "golden: a\\tb\\x01c" in goldens.compare("ctl.txt", "a b c\n").difference

  # SPEC: GLD-05
  test "Given a name of one character, When compared, Then it is a name like any other":
    let goldens = fresh()
    put("a", "x")
    check goldens.compare("a", "x").matched

  # SPEC: GLD-03
  test "Given no golden file, When compared, Then it does not match and says the file is missing, the output is written as received, and no golden file is made":
    let goldens = fresh()
    let outcome = goldens.compare("new/reply.txt", "hello\n")
    check not outcome.matched
    check "no golden file" in outcome.difference
    check readFile(root / "new" / "reply.txt.received") == "hello\n"
    check not fileExists(root / "new" / "reply.txt")

  # SPEC: GLD-04
  test "Given a received file left by an earlier run, When the output now matches, Then the received file is gone":
    let goldens = fresh()
    put("reply.txt", "ok\n")
    check not goldens.compare("reply.txt", "no\n").matched
    check fileExists(root / "reply.txt.received")
    check goldens.compare("reply.txt", "ok\n").matched
    check not fileExists(root / "reply.txt.received")

  # SPEC: GLD-05
  test "Given a name that is absolute, climbs out of the root, or is empty, When compared, Then each is refused and nothing is written outside":
    let goldens = fresh()
    for name in ["/etc/passwd", "../outside.txt", "a/../../outside.txt", "", "a/..", "."]:
      checkpoint name
      expect GoldenError: discard goldens.compare(name, "x")
    check not fileExists(parentDir(root) / "outside.txt.received")

suite "accepting an output":
  # SPEC: ACC-01
  test "Given the accepting mode, When an output is compared, Then it becomes the golden file, directories and all, a received file is removed, and the outcome says it was accepted":
    let goldens = fresh(gmAccept)
    put("deep/er/reply.txt.received", "stale\n")
    let outcome = goldens.compare("deep/er/reply.txt", "fresh\n")
    check outcome.matched
    check outcome.accepted
    check readFile(root / "deep" / "er" / "reply.txt") == "fresh\n"
    check not fileExists(root / "deep" / "er" / "reply.txt.received")

  # SPEC: ACC-01
  test "Given the accepting mode and a directory that does not exist yet, When an output is compared, Then the directory is made":
    let goldens = fresh(gmAccept)
    check goldens.compare("not/yet/reply.txt", "fresh\n").accepted
    check readFile(root / "not" / "yet" / "reply.txt") == "fresh\n"

  # SPEC: ACC-02
  test "Given GOLDEN_ACCEPT unset, empty, 1, or another word, When the mode is read, Then it is verifying, verifying, accepting, and refused":
    let (hadAccept, hadCi) = (existsEnv("GOLDEN_ACCEPT"), existsEnv("CI"))
    let (wasAccept, wasCi) = (getEnv("GOLDEN_ACCEPT"), getEnv("CI"))
    defer:
      if hadAccept: putEnv("GOLDEN_ACCEPT", wasAccept) else: delEnv("GOLDEN_ACCEPT")
      if hadCi: putEnv("CI", wasCi) else: delEnv("CI")
    delEnv("CI")
    delEnv("GOLDEN_ACCEPT")
    check modeFromEnv() == gmVerify
    putEnv("GOLDEN_ACCEPT", "")
    check modeFromEnv() == gmVerify
    putEnv("GOLDEN_ACCEPT", "1")
    check modeFromEnv() == gmAccept
    putEnv("GOLDEN_ACCEPT", "yes")
    expect GoldenError: discard modeFromEnv()

  # SPEC: ACC-02
  test "Given CI set, When accepting is asked for, Then it is refused; verifying is not":
    let (hadAccept, hadCi) = (existsEnv("GOLDEN_ACCEPT"), existsEnv("CI"))
    let (wasAccept, wasCi) = (getEnv("GOLDEN_ACCEPT"), getEnv("CI"))
    defer:
      if hadAccept: putEnv("GOLDEN_ACCEPT", wasAccept) else: delEnv("GOLDEN_ACCEPT")
      if hadCi: putEnv("CI", wasCi) else: delEnv("CI")
    putEnv("CI", "true")
    putEnv("GOLDEN_ACCEPT", "1")
    expect GoldenError: discard modeFromEnv()
    delEnv("GOLDEN_ACCEPT")
    check modeFromEnv() == gmVerify

suite "replacing what changes from run to run":
  # SPEC: SCR-01
  test "Given text between two marks, twice, When replaced, Then each stretch between the marks is the placeholder and the marks stay; an opening mark that is never closed is left alone":
    let scrub = between("\"nonce\":\"", "\"", "<nonce>")
    check scrub("{\"nonce\":\"a1\",\"x\":1,\"nonce\":\"zz9\"}") == "{\"nonce\":\"<nonce>\",\"x\":1,\"nonce\":\"<nonce>\"}"
    check scrub("{\"nonce\":\"never closed") == "{\"nonce\":\"never closed"
    check scrub("nothing here") == "nothing here"
    expect GoldenError: discard between("", "\"", "x")
    expect GoldenError: discard between("a", "", "x")

  # SPEC: SCR-02
  test "Given runs of hexadecimal digits, When those of 8 or more are replaced, Then shorter runs stay, a 0x before a run stays, and letters outside a-f end a run":
    let scrub = hexRuns(8, "<hex>")
    check scrub("tx 0xDEADbeef0123 ok") == "tx 0x<hex> ok"
    check scrub("short abc123 stays") == "short abc123 stays"
    check scrub("sig=0123456789abcdefg") == "sig=<hex>g"
    check scrub("12345678") == "<hex>"
    expect GoldenError: discard hexRuns(0, "<hex>")

  # SPEC: SCR-02
  test "Given runs of one digit or more are replaced, When a 0x stands before a run, before another letter, and at the end, Then only the 0x before a run stays":
    let scrub = hexRuns(1, "<h>")
    check scrub("0x1f 0X2 0xg 0x") == "0x<h> 0X<h> <h>xg <h>x"
    check scrub("ax1 x0") == "<h>x<h> x<h>"
    check scrub("0x1") == "0x<h>"

  # SPEC: SCR-03
  test "Given two replacements, When an output is compared, Then they are applied in order before the comparison, and what is written is the replaced text":
    let goldens = fresh()
    put("pay.txt", "at=<time> sig=0x<hex>\n")
    let scrubs = [between("at=", " ", "<time>"), hexRuns(8, "<hex>")]
    check goldens.compare("pay.txt", "at=2026-10-07T03:00:00Z sig=0xabcdef0123456789\n", scrubs).matched
    let other = goldens.compare("pay.txt", "at=2026-10-08T00:00:00Z sig=0xabcdef0123456789 extra\n", scrubs)
    check not other.matched
    check readFile(root / "pay.txt.received") == "at=<time> sig=0x<hex> extra\n"
    # in order: the first replacement's placeholder is what the second sees
    let chained = [between("[", "]", "deadbeef00"), hexRuns(8, "<hex>")]
    put("chain.txt", "[<hex>]\n")
    check goldens.compare("chain.txt", "[anything]\n", chained).matched

suite "golden files no test compares":
  # SPEC: ORP-01
  test "Given three golden files of which one was compared, and a received file, When the orphans are asked for, Then they are the other two, in order, without the received file":
    let goldens = fresh()
    put("b/used.txt", "x")
    put("a/old.txt", "x")
    put("z.txt", "x")
    discard goldens.compare("b/used.txt", "x")
    discard goldens.compare("missing.txt", "y")       # leaves missing.txt.received
    check goldens.orphans() == @["a/old.txt", "z.txt"]

removeDir(root)
