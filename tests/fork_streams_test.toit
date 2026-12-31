// Copyright (C) 2026 Toit contributors.
// Use of this source code is governed by a Zero-Clause BSD license that can
// be found in the tests/TESTS_LICENSE file.

import expect show *
import host.directory
import host.file
import host.pipe
import system

import .utils

/** Tests that a subprocess uses the streams that are given to $pipe.fork. */
main args:
  toit-exe := args[0]
  check-toit-exe toit-exe

  tmp-dir := directory.mkdtemp "/tmp/fork-streams-test-"
  try:
    test-files-of-several-children tmp-dir
    test-standard-streams toit-exe
    // The other tests need the tools of POSIX systems.
    if system.platform != system.PLATFORM-WINDOWS:
      test-pipes
      test-files tmp-dir
      test-shared-streams tmp-dir
      test-used-streams tmp-dir
  finally:
    directory.rmdir --recursive tmp-dir

echo-command text/string -> List:
  if system.platform == system.PLATFORM-WINDOWS: return ["cmd", "/c", "echo", text]
  return ["echo", text]

/** Files stay open, and can be given to several children. */
test-files-of-several-children tmp-dir/string:
  path := "$tmp-dir/several"
  output := file.Stream.for-write path
  try:
    ["first", "second"].do: | text/string |
      command := echo-command text
      process := pipe.fork command[0] command --stdout=output
      expect-null process.stdout
      expect-equals 0 (pipe.exit-code process.wait)
      output.out.write "parent\n"
  finally:
    output.close
  lines := (file.read-contents path).to-string.trim.split "\n"
  expect-list-equals ["first", "parent", "second", "parent"] (lines.map: it.trim)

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
  expect-equals 0 (pipe.exit-code process.wait)

  errors := pipe.Stream --child-to-parent
  process = pipe.fork "sh" ["sh", "-c", "echo problem >&2"] --stderr=errors
  expect-equals "problem\n" errors.in.read-all.to-string
  errors.close
  process.wait

  third := pipe.Stream --child-to-parent
  process = pipe.fork "sh" ["sh", "-c", "echo three >&3"] --file-descriptor-3=third
  expect-equals "three\n" third.in.read-all.to-string
  third.close
  process.wait

test-files tmp-dir/string:
  file.write-contents --path="$tmp-dir/in" "content"
  input := file.Stream.for-read "$tmp-dir/in"
  output := file.Stream.for-write "$tmp-dir/out"
  // The files stay open if the program can't be started.
  expect-not-null (catch: pipe.fork "/no-such-program" ["x"] --stdin=input --stdout=output)
  process := pipe.fork "cat" ["cat"] --stdin=input --stdout=output
  process.wait
  // They also stay open if it was started.
  output.out.write "|parent"
  input.close
  output.close
  expect-equals "content|parent" (file.read-contents "$tmp-dir/out").to-string

/** The same stream can be used for stdout and stderr. */
test-shared-streams tmp-dir/string:
  command := ["sh", "-c", "echo out; echo err >&2"]
  shared := pipe.Stream --child-to-parent
  process := pipe.fork "sh" command --stdout=shared --stderr=shared
  expect-equals "out\nerr\n" shared.in.read-all.to-string
  shared.close
  process.wait

  output := file.Stream.for-write "$tmp-dir/shared"
  (pipe.fork "sh" command --stdout=output --stderr=output).wait
  output.close
  expect-equals "out\nerr\n" (file.read-contents "$tmp-dir/shared").to-string

/**
Tests that a pipe can't be given to a second subprocess.
The end for the child was closed, and its number might already be used for
  something else.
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

/** The standard streams of a process can be given to its children, and stay open. */
test-standard-streams toit-exe/string:
  with-compiled --toit-exe=toit-exe "tests/fork_streams_child.toit": | compiled-path/string |
    process := pipe.fork --create-stdout --create-stderr compiled-path [compiled-path]
    output := process.stdout.in.read-all.to-string
    errors := process.stderr.in.read-all.to-string
    process.stdout.close
    process.stderr.close
    expect-equals 0 (pipe.exit-code process.wait)
    lines := (output.trim.split "\n").map: it.trim
    expect-list-equals ["redirected", "same", "still open"] lines
    expect-equals "" errors
