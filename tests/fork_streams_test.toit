// Copyright (C) 2026 Toit contributors.
// Use of this source code is governed by a Zero-Clause BSD license that can
// be found in the tests/TESTS_LICENSE file.

import expect show *
import host.directory
import host.file
import host.pipe
import system

/** Tests that a subprocess uses the streams that are given to $pipe.fork. */
main:
  if system.platform == system.PLATFORM-WINDOWS: return

  test-pipes
  tmp-dir := directory.mkdtemp "/tmp/fork-streams-test-"
  try:
    test-files tmp-dir
    test-used-streams tmp-dir
  finally:
    directory.rmdir --recursive tmp-dir
  test-standard-streams

test-pipes:
  to-child := pipe.Stream --parent-to-child
  from-child := pipe.Stream --child-to-parent
  process := pipe.fork "cat" ["cat"] --stdin=to-child --stdout=from-child
  expect-null process.stdin
  expect-null process.stdout
  to-child.out.write "hello"
  to-child.out.close
  expect-equals "hello" from-child.in.read-all.to-string
  from-child.close
  process.wait
  expect-equals 0 process.exit-code

  errors := pipe.Stream --child-to-parent
  process = pipe.fork "sh" ["sh", "-c", "echo problem >&2"] --stderr=errors
  expect-equals "problem\n" errors.in.read-all.to-string
  errors.close
  process.wait

test-files tmp-dir/string:
  file.write-contents --path="$tmp-dir/in" "content"
  input := file.Stream.for-read "$tmp-dir/in"
  output := file.Stream.for-write "$tmp-dir/out"
  // The files stay open if the program can't be started.
  expect-not-null (catch: pipe.fork "/no-such-program" ["x"] --stdin=input --stdout=output)
  process := pipe.fork "cat" ["cat"] --stdin=input --stdout=output
  process.wait
  expect-equals "content" (file.read-contents "$tmp-dir/out").to-string

  // The files were closed when the program started. Closing them again must
  // not close a file that has got the same descriptor in the meantime.
  others := List 4: file.Stream.for-read "$tmp-dir/in"
  input.close
  output.close
  others.do:
    expect-equals "content" it.in.read-all.to-string
    it.close

/**
Tests that a stream can't be given to a second subprocess.
Its descriptor was closed, and the number might already be used for something else.
*/
test-used-streams tmp-dir/string:
  from-child := pipe.Stream --child-to-parent
  (pipe.fork "echo" ["echo", "first"] --stdout=from-child).wait
  other := file.Stream.for-write "$tmp-dir/other"
  expect-throw "ALREADY_CLOSED": pipe.fork "echo" ["echo", "second"] --stdout=from-child
  expect-throw "ALREADY_CLOSED": pipe.fork "true" ["true"] --file-descriptor-3=from-child
  other.out.write "other"
  other.close
  expect-equals "other" (file.read-contents "$tmp-dir/other").to-string
  expect-equals "first\n" from-child.in.read-all.to-string
  from-child.close

  // The same is true for the pipes that 'fork' creates.
  process := pipe.fork "echo" ["echo", "x"] --create-stdout
  expect-throw "ALREADY_CLOSED": pipe.fork "cat" ["cat"] --stdin=process.stdout
  expect-equals "x\n" process.stdout.in.read-all.to-string
  process.stdout.close
  process.wait

  closed := file.Stream.for-read "$tmp-dir/other"
  closed.close
  expect-throw "ALREADY_CLOSED": pipe.fork "cat" ["cat"] --stdin=closed

test-standard-streams:
  process := pipe.fork "true" ["true"] --stdin=pipe.stdin --stdout=pipe.stdout --stderr=pipe.stderr
  process.wait
  print "This process can still write to stdout."
  expect-throw "INVALID_ARGUMENT": pipe.fork "true" ["true"] --stderr=pipe.stdout
