require "test_helper"

class ApplicationJobTest < ActiveJob::TestCase
  test "memo jobs discard work whose memo was deleted" do
    assert_nothing_raised do
      GenerateEmbeddingJob.perform_now(SecureRandom.uuid)
    end
  end
end
