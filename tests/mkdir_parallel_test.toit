// Copyright (C) 2026 Toit contributors
// Use of this source code is governed by a Zero-Clause BSD license that can
// be found in the tests/TESTS_LICENSE file.

import expect show *
import host.directory
import host.file

import .utils

PROCESSES ::= 4
ROUNDS ::= 200

main:
  with-tmp-dir: | dir/string |
    start := Time.monotonic-us + 200_000
    PROCESSES.repeat: | id/int |
      spawn:: create-directories dir --id=id --start=start

    with-timeout --ms=30_000:
      PROCESSES.repeat: | id/int |
        result := "$dir/result-$id"
        while not file.is-file result: sleep --ms=10
        expect-equals "OK" (file.read-contents result).to-string

/** Creates the same directories as the other processes, at the same time. */
create-directories dir/string --id/int --start/int -> none:
  error := catch:
    ROUNDS.repeat: | round/int |
      // Start each round together.
      while Time.monotonic-us < start + round * 2_000: null
      directory.mkdir --recursive "$dir/$round/a/b/c"
  // Rename the file, so that the main process doesn't see it without content.
  file.write-contents (error ? "$error" : "OK") --path="$dir/tmp-$id"
  file.rename "$dir/tmp-$id" "$dir/result-$id"
