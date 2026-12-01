# google-cloud-cpp's storage tests

[google-cloud-cpp](https://github.com/googleapis/google-cloud-cpp) has
integration tests of its storage client, which Google runs against GCS and
against its own emulator. Here they run against Labaz's gcs facade, to check
it with a client and with expectations that are not ours.

```sh
test/google-cloud-cpp/fetch.sh /tmp/gcs-tests
test/google-cloud-cpp/run.py --labaz build/dev/labaz --tests /tmp/gcs-tests --output /tmp/gcs-output
```

`run.py` starts a fresh `labaz` for every test program, creates the buckets
the tests expect, and fails if a test fails or does not finish, or if `labaz`
does not exit cleanly. The programs' and the servers' logs are in the output
directory. It needs `requests` and the `openssl` command.

## What does not run

[exclusions.txt](exclusions.txt) lists the tests that are left out, with the
reason for each group: what [docs/gcs-protocol.md](../../docs/gcs-protocol.md)
says is not supported yet, what Labaz lacks without the page saying so, and
the tests of Google's emulator rather than of GCS.

A change that adds to what the facade supports removes the entries it makes
pass. A test that fails for a reason not in the list is a bug to fix, not an
entry to add.

The library retries a `501` for two minutes, so a test that needs something
Labaz does not have takes that long to fail.

## The test programs

The tests are C++ programs that take minutes to build, so `fetch.sh`
downloads them built: this architecture's archive from where [pins](pins)
says, which it checks against the checksum there. They link the libraries of the image Labaz is built in
(`container/Containerfile`), and run in it with `abseil-cpp`, `gtest`,
`gmock`, `libcurl` and `google-crc32c` installed.

`build.sh` builds the archive of the architecture it runs on, from the
google-cloud-cpp commit in `pins`:

```sh
podman run --rm -v .:/src:ro -v /tmp/gcs-build:/build <the image> \
    /src/test/google-cloud-cpp/build.sh /build/work /build/out
```

To move to another google-cloud-cpp commit, change it in `pins`, build on
x86_64 and on aarch64, publish the two archives, and put their URL and the
checksums `build.sh` printed into `pins`.
