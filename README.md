# nim-golden

出力を、人が見た 1 つのファイルとバイト単位で比べる。

```nim
import std/unittest
import golden

let goldens = newGoldenSet("tests/golden", modeFromEnv())

test "支払い要求の本文":
  let outcome = goldens.compare("payment-required.json", body,
    [between("\"nonce\":\"", "\"", "<nonce>"), hexRuns(16, "<hex>")])
  checkpoint outcome.difference
  check outcome.matched
```

- 検査はゴールデンを書き換えない。食い違った出力は隣の `.received` に書かれる。
- 受け入れるのは `GOLDEN_ACCEPT=1` のときだけ。`CI` が設定されている場所では拒む。
- 比較はバイト単位で、改行も揃えない。
- 時刻・nonce・署名のように毎回変わる部分は、置き換えてから比べる (`between`、`hexRuns`、自分で書いた `Scrubber`)。
- `orphans()` は、どのテストも比べなかったゴールデンを列挙する。

ゴールデンにしてよいのは、**外との約束になっている出力だけ** (通信の本文、ファイル形式、CLI の出力)。内部の構造の印字をゴールデンにすると、実装を変えるたびに壊れる。理由は `docs/adr/ADR-GLD-0001-golden-files.md`。
