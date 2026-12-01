# aws-sdk-cpp's S3 integration tests

The [AWS SDK for C++](https://github.com/aws/aws-sdk-cpp) has integration
tests of its S3 client, `tests/aws-cpp-sdk-s3-integration-tests`, that AWS
runs against S3. Here they run against Labaz's s3 facade, as a check of the
facade that Labaz's authors did not write.

```sh
test/aws-sdk-cpp/build.sh <directory>
test/aws-sdk-cpp/run.py --labaz build/dev/labaz --tests <directory>/bin --output <new directory>
```

`build.sh` fetches the SDK release it names and builds the test program;
the SDK has no binaries to download. `run.py` starts a server, runs the
program against it, and fails if a test fails, the program does not finish
or the server does not exit cleanly. The logs of both are in the output
directory.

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
