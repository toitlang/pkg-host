// Copyright (C) 2026 Toit contributors
// Use of this source code is governed by a Zero-Clause BSD license that can
// be found in the tests/TESTS_LICENSE file.

import expect show *
import host.directory
import host.file
import host.pipe
import system

import .utils

/** Returns the number of open file descriptors of this program. */
open-descriptors -> int:
  stream := directory.DirectoryStream "/proc/self/fd"
  result := 0
  while stream.next: result++
  stream.close
  return result

/**
Returns the number of descriptors that are lost for 5 programs that can't be started.

Some SDK versions lose a descriptor for each of them. That isn't related
  to the pipes of this package.
*/
descriptors-lost-by-sdk -> int:
  before := open-descriptors
  5.repeat: expect-throws: pipe.run-program "no-such-program" "arg"
  return open-descriptors - before

expect-no-leak --lost-by-sdk/int=0 [block]:
  // The first call may open descriptors that stay open.
  block.call
  before := open-descriptors + lost-by-sdk
  5.repeat: block.call
  // The system may close a descriptor with a small delay.
  with-timeout --ms=5_000:
    while open-descriptors > before: sleep --ms=10

main:
  // The test needs the '/proc' file system.
  if system.platform != system.PLATFORM-LINUX: return

  // The first call may open descriptors that stay open.
  descriptors-lost-by-sdk
  lost-by-sdk := descriptors-lost-by-sdk
  expect-no-leak --lost-by-sdk=lost-by-sdk: expect-throws: pipe.to "no-such-program" "arg"
  expect-no-leak --lost-by-sdk=lost-by-sdk: expect-throws: pipe.from "no-such-program" "arg"
  expect-no-leak --lost-by-sdk=lost-by-sdk: expect-throws: pipe.backticks "no-such-program" "arg"
  expect-no-leak: expect-throws: pipe.backticks "printf" "\\377"  // Not valid UTF-8.
  expect-no-leak: expect-throws: pipe.backticks "false" "arg"
  expect-no-leak: expect-equals "x" (pipe.backticks "printf" "x")

  with-tmp-dir: | dir/string |
    pid-path := "$dir/pid"
    script := "echo \$\$ > '$pid-path'; exec sleep 0.3"
    expect-no-leak:
      expect-throws: with-timeout --ms=100: pipe.backticks "sh" "-c" script
    // The child must not stay around as a zombie. SDKs before v2.0.0 don't clean up
    // children that nobody waits for.
    if not system.vm-sdk-version.starts-with "v2.0.0-alpha":
      pid := (file.read-contents pid-path).to-string.trim
      expect (file.is-directory "/proc/$pid")
      with-timeout --ms=10_000:
        while file.is-directory "/proc/$pid": sleep --ms=20

expect-throws [block]:
  expect-not-null (catch block)
