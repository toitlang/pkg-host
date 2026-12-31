// Copyright (C) 2026 Toit contributors.
// Use of this source code is governed by a Zero-Clause BSD license that can
// be found in the tests/TESTS_LICENSE file.

import expect show *
import host.directory
import host.pipe
import monitor
import system show platform PLATFORM-FREERTOS PLATFORM-LINUX PLATFORM-WINDOWS

main:
  // FreeRTOS cannot launch host subprocesses.
  if platform == PLATFORM-FREERTOS: return
  // Windows has no 'cat' and 'sleep' commands.
  if platform == PLATFORM-WINDOWS: return

  test-close-in-canceled-task
  test-interrupted-backticks

/** A pipe can be closed in the 'finally' block of a canceled task. */
test-close-in-canceled-task:
  process := pipe.fork --create-stdin --create-stdout "cat" ["cat"]
  descriptors := count-descriptors
  done := monitor.Latch
  closer := task::
    try:
      sleep --ms=60_000
    finally:
      try:
        process.stdin.close
      finally:
        critical-do: done.set null
  yield
  closer.cancel
  done.get
  if descriptors: expect-descriptors descriptors - 1

  // The child ends when its input is closed.
  with-timeout --ms=10_000:
    expect-equals 0 process.stdout.in.read-all.size
    process.wait
  expect-equals 0 process.exit-code
  process.stdout.close

/** A timeout must not leave the pipe to the child open. */
test-interrupted-backticks:
  // Makes sure that everything that stays open is already allocated.
  expect-equals "hi" (pipe.backticks "echo" "hi").trim
  descriptors := count-descriptors
  3.repeat:
    expect-throw DEADLINE-EXCEEDED-ERROR:
      with-timeout --ms=20: pipe.backticks "sleep" "2"
  if descriptors: expect-descriptors descriptors
  expect-throw "false: exited with status 1": pipe.backticks ["false"]
  if descriptors: expect-descriptors descriptors

/**
Checks that at most $limit descriptors are open.

The VM closes them asynchronously. When the limit was determined, earlier ones
  might still have been open.
*/
expect-descriptors limit/int:
  100.repeat:
    if count-descriptors <= limit: return
    sleep --ms=20
  expect count-descriptors <= limit

/** The number of open file descriptors, or null if it isn't known. */
count-descriptors -> int?:
  if platform != PLATFORM-LINUX: return null
  result := 0
  stream := directory.DirectoryStream "/proc/self/fd"
  while stream.next: result++
  stream.close
  return result
