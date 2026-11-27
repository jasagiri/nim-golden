## Golden files (ADR-GLD-0001).
##
## An output is compared, byte for byte, with a file a person has looked
## at. Comparing never changes that file: an output that differs is written
## beside it as `<file>.received`, and the outcome says where the two part.
## The golden file is written only in the accepting mode, which has to be
## asked for (`GOLDEN_ACCEPT=1`) and is refused where `CI` is set.

import std/[os, strutils, sets, algorithm, envvars]

type
  GoldenError* = object of CatchableError

  GoldenMode* = enum
    gmVerify    ## compare; never write a golden file
    gmAccept    ## the output becomes the golden file

  Scrubber* = proc(text: string): string {.raises: [].}
    ## Replaces what changes from run to run (a time, a nonce, a signature).

  GoldenOutcome* = object
    matched*: bool
    accepted*: bool         ## the golden file was written from this output
    goldenPath*: string
    receivedPath*: string   ## where the output was written when it did not match
    difference*: string     ## where the two part; "" when they match

  GoldenSet* = ref object
    ## The golden files under one directory, and which of them were compared.
    root: string
    mode: GoldenMode
    compared: HashSet[string]

const receivedSuffix = ".received"

proc modeFromEnv*(): GoldenMode {.raises: [GoldenError].} =
  ## Accepting when `GOLDEN_ACCEPT` is `1`, verifying when it is unset or
  ## empty. Accepting is refused where `CI` is set: a golden file is
  ## accepted by a person who has read it.
  let asked = getEnv("GOLDEN_ACCEPT")
  if asked.len == 0: return gmVerify
  if asked != "1":
    raise newException(GoldenError, "GOLDEN_ACCEPT is \"" & asked & "\"; it is 1 to accept, or unset")
  if existsEnv("CI"):
    raise newException(GoldenError, "golden files are not accepted where CI is set")
  gmAccept

proc newGoldenSet*(root: string; mode = gmVerify): GoldenSet {.raises: [].} =
  GoldenSet(root: root, mode: mode)

proc checkedName(name: string): string {.raises: [GoldenError].} =
  ## `name` with its separators made the system's, or an error if it does
  ## not stay under the root.
  if name.len == 0: raise newException(GoldenError, "a golden file needs a name")
  if name.isAbsolute: raise newException(GoldenError, "the name " & name & " is absolute; it is relative to the root")
  var parts: seq[string]
  for part in name.split({'/', '\\'}):
    if part.len == 0 or part == ".": continue
    if part == "..": raise newException(GoldenError, "the name " & name & " climbs out of the root")
    parts.add part
  if parts.len == 0: raise newException(GoldenError, "the name " & name & " names no file")
  parts.join($DirSep)

proc shown(line: string): string {.raises: [].} =
  ## The line with what cannot be seen made visible: a carriage return
  ## is the difference as often as not.
  for c in line:
    case c
    of '\r': result.add "\\r"
    of '\t': result.add "\\t"
    of '\x00' .. '\x08', '\x0B', '\x0C', '\x0E' .. '\x1F', '\x7F':
      result.add "\\x" & toHex(ord(c), 2)
    else: result.add c

proc firstDifference(golden, actual: string): string {.raises: [].} =
  let wanted = golden.split('\n')
  let got = actual.split('\n')
  for i in 0 ..< max(wanted.len, got.len):
    if i >= wanted.len:
      return "line " & $(i + 1) & ": the golden file ends; the output goes on with " & shown(got[i])
    if i >= got.len:
      return "line " & $(i + 1) & ": the output ends; the golden file goes on with " & shown(wanted[i])
    if wanted[i] != got[i]:
      return "line " & $(i + 1) & ":\n  golden: " & shown(wanted[i]) & "\n  output: " & shown(got[i])
  "the two differ in bytes no line shows"

proc compare*(goldens: GoldenSet; name, output: string; scrub: openArray[Scrubber] = []): GoldenOutcome
             {.raises: [GoldenError].} =
  ## Compares `output`, after `scrub`, with the golden file `name` under
  ## the set's root.
  let relative = checkedName(name)
  goldens.compared.incl relative
  var text = output
  for replace in scrub: text = replace(text)
  result.goldenPath = goldens.root / relative
  let received = result.goldenPath & receivedSuffix
  try:
    if goldens.mode == gmAccept:
      createDir(parentDir(result.goldenPath))
      writeFile(result.goldenPath, text)
      removeFile(received)
      result.matched = true
      result.accepted = true
      return
    if fileExists(result.goldenPath):
      let golden = readFile(result.goldenPath)
      if golden == text:
        removeFile(received)      # a leftover of a run that did not match
        result.matched = true
        return
      result.difference = firstDifference(golden, text)
    else:
      result.difference = "there is no golden file " & result.goldenPath &
        "; read the received file, and accept it with GOLDEN_ACCEPT=1 if it is right"
    createDir(parentDir(received))
    writeFile(received, text)
    result.receivedPath = received
  except IOError as e:
    raise newException(GoldenError, "golden file " & result.goldenPath & ": " & e.msg)
  except OSError as e:
    raise newException(GoldenError, "golden file " & result.goldenPath & ": " & e.msg)

proc orphans*(goldens: GoldenSet): seq[string] {.raises: [GoldenError].} =
  ## The files under the root that this set never compared, by relative
  ## path, in order. Received files are not golden files.
  try:
    for path in walkDirRec(goldens.root, relative = true):
      if path.endsWith(receivedSuffix): continue
      if path notin goldens.compared: result.add path.replace(DirSep, '/')
  except OSError as e:
    raise newException(GoldenError, "reading " & goldens.root & ": " & e.msg)
  result.sort()

# ─── scrubbers ──────────────────────────────────────────────────────────────

proc between*(prefix, suffix, placeholder: string): Scrubber {.raises: [GoldenError].} =
  ## Every stretch between `prefix` and the next `suffix` becomes
  ## `placeholder`; the two marks stay.
  if prefix.len == 0 or suffix.len == 0:
    raise newException(GoldenError, "a replacement between marks needs both marks")
  result = proc(text: string): string {.raises: [].} =
    var at = 0
    while true:
      let opening = text.find(prefix, at)
      if opening < 0: break
      let inside = opening + prefix.len
      let closing = text.find(suffix, inside)
      if closing < 0: break       # never closed: left as it is
      result.add text[at ..< inside]
      result.add placeholder
      result.add suffix
      at = closing + suffix.len
    result.add text[at .. ^1]

proc hexRuns*(minLen: int; placeholder: string): Scrubber {.raises: [GoldenError].} =
  ## Every run of `minLen` or more hexadecimal digits becomes
  ## `placeholder`. A `0x` before the run stays.
  if minLen < 1: raise newException(GoldenError, "a run is of at least one digit")
  result = proc(text: string): string {.raises: [].} =
    var at = 0
    while at < text.len:
      if text[at] in HexDigits:
        # "0x" is a 0 and a mark, not two digits of the run
        if text[at] == '0' and at + 1 < text.len and text[at + 1] in {'x', 'X'} and
           at + 2 < text.len and text[at + 2] in HexDigits:
          result.add text[at .. at + 1]
          at += 2
        var stop = at
        while stop < text.len and text[stop] in HexDigits: inc stop
        if stop - at >= minLen: result.add placeholder
        else: result.add text[at ..< stop]
        at = stop
      else:
        result.add text[at]
        inc at
