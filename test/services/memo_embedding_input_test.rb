require "test_helper"

class MemoEmbeddingInputTest < ActiveSupport::TestCase
  test "cloud input includes server content and image descriptions" do
    memo = memos(:cloud_text)
    memo.metadata = { "images" => [ { "description" => "orange cat" } ] }

    input = MemoEmbeddingInput.for(memo)
    assert_includes input, "Milk, eggs, bread"
    assert_includes input, "orange cat"
    assert_includes input, "Grocery list"
  end

  test "Full Privacy input contains synchronized metadata only" do
    memo = memos(:local_voice)
    # Bypass model guards to prove even compromised legacy columns are not read.
    memo.text_content = "PRIVATE TRANSCRIPT"
    memo.metadata = { "images" => [ { "description" => "PRIVATE IMAGE" } ] }

    input = MemoEmbeddingInput.for(memo)
    assert_includes input, "Private idea"
    assert_includes input, "Idea"
    assert_includes input, "private"
    assert_not_includes input, "PRIVATE TRANSCRIPT"
    assert_not_includes input, "PRIVATE IMAGE"
  end
end
