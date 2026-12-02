# aws-sdk-cpp's S3 integration tests

The [AWS SDK for C++](https://github.com/aws/aws-sdk-cpp) has integration
tests of its S3 client, `tests/aws-cpp-sdk-s3-integration-tests`, that AWS
runs against S3. Here they run against Labaz's s3 facade, as a check of the
facade that Labaz's authors did not write.

```sh
test/aws-sdk-cpp/fetch.sh /tmp/s3-tests
test/aws-sdk-cpp/run.py --labaz build/dev/labaz --tests /tmp/s3-tests --output /tmp/s3-output
```

`run.py` starts a server, runs the test program against it, and fails if a
test fails, the program does not finish or the server does not exit cleanly.
The logs of both are in the output directory.

## What is not run

[exclusions.txt](exclusions.txt) lists the tests that are not run, with the
reason for each: something that [the facade](../../docs/s3-protocol.md) does
not support yet, or something only AWS has. A change that makes the facade
support more removes the entries of the tests it makes pass. A test that
fails for another reason is a bug to fix, not an entry to add.

## How the tests are made to fit

- They take the server's address from `AWS_ENDPOINT_URL_S3`, which SDKs
  before 1.11.685 do not read.
- `AWS_REQUEST_CHECKSUM_CALCULATION=when_required` keeps the SDK from
  sending every upload as aws-chunked, which the facade does not support
  yet. The tests that ask for a checksum are excluded for that.
- [skip-bucket-tagging.patch](skip-bucket-tagging.patch) is applied to the
  tests: their fixture tags every bucket it makes, so that AWS can find
  leftovers in its account, and fails the test if it cannot. The facade has
  no bucket tagging. Nothing reads the tags.

## The test program

The SDK has no built tests to download, and building the program takes about
two minutes on a CI runner, so `fetch.sh` downloads it built: this
architecture's archive from where [pins](pins) says, which it checks against
the checksum there. The program links the libraries of the image Labaz is
built in (`container/Containerfile`), and runs in it as it is.

`build.sh` builds the archive of the architecture it runs on, from the SDK
release in `pins`:

```sh
podman run --rm -v .:/src:ro -v /tmp/s3-build:/build <the image> \
    /src/test/aws-sdk-cpp/build.sh /build/work /build/out
```

To move to another SDK release, change it in `pins`, build on x86_64 and on
aarch64, publish the two archives, and put their URL and the checksums
`build.sh` printed into `pins`.
