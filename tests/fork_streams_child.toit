// Copyright (C) 2026 Toit contributors.
// Use of this source code is governed by a Zero-Clause BSD license that can
// be found in the tests/TESTS_LICENSE file.

import host.pipe
import system

/** Gives its own standard streams to other programs. See 'fork_streams_test.toit'. */
main args:
  if args.size > 0:
    stream := args[0] == "stderr" ? pipe.stderr : pipe.stdout
    stream.out.write "$args[1]\n"
    return

  program := system.program-path
  // The errors of the child go to the output of this program.
  process := pipe.fork program [program, "stderr", "redirected"] --stderr=pipe.stdout
  if (pipe.exit-code process.wait) != 0: throw "FAILED"
  process = pipe.fork program [program, "stdout", "same"]
      --stdin=pipe.stdin
      --stdout=pipe.stdout
      --stderr=pipe.stderr
  if (pipe.exit-code process.wait) != 0: throw "FAILED"
  pipe.stdout.out.write "still open\n"
