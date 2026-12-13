resource "aws_s3_bucket" "my_bucket" {
  bucket = "my-bucket"
}

resource "aws_s3_object" "test_file" {
  bucket  = aws_s3_bucket.my_bucket.id
  key     = "test.txt"
  content = "hello_world"
}

# aws s3 mb s3://my-bucket
# echo -n "hello_world" | aws s3 cp - s3://my-bucket/test.txt

# aws s3 ls
# aws s3 ls s3://my-bucket
# aws s3 cp s3://my-bucket/test.txt -