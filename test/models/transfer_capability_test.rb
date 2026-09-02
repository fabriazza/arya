require "test_helper"

class TransferCapabilityTest < ActiveSupport::TestCase
  test "issued bearer token is single-use and direction-scoped" do
    capability, token = TransferCapability.issue!(user: users(:one), memo: memos(:local_voice), direction: :to_cloud)
    assert_nil TransferCapability.find(capability.id).token_digest[/#{Regexp.escape(token)}/]
    assert_equal capability, TransferCapability.consume(token, direction: :to_cloud)
    assert_nil TransferCapability.consume(token, direction: :to_cloud)
  end

  test "expired token cannot be consumed" do
    _capability, token = TransferCapability.issue!(user: users(:one), memo: memos(:local_voice), direction: :to_cloud)
    TransferCapability.last.update!(expires_at: 1.second.ago)
    assert_nil TransferCapability.consume(token, direction: :to_cloud)
  end
end
