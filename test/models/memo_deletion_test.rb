require "test_helper"

class MemoDeletionTest < ActiveSupport::TestCase
  test "requires one tombstone per user and memo" do
    user = users(:one)
    memo_id = SecureRandom.uuid
    user.memo_deletions.create!(memo_id: memo_id, deleted_at: Time.current)

    duplicate = user.memo_deletions.build(memo_id: memo_id, deleted_at: Time.current)

    assert_not duplicate.valid?
    assert_includes duplicate.errors[:memo_id], "has already been taken"
  end

  test "after and through scopes bound the deletion window" do
    user = users(:one)
    old = user.memo_deletions.create!(memo_id: SecureRandom.uuid, deleted_at: 2.days.ago)
    current = user.memo_deletions.create!(memo_id: SecureRandom.uuid, deleted_at: 1.hour.ago)
    future = user.memo_deletions.create!(memo_id: SecureRandom.uuid, deleted_at: 1.day.from_now)

    result = user.memo_deletions.after(1.day.ago).through(Time.current)

    assert_includes result, current
    assert_not_includes result, old
    assert_not_includes result, future
  end
end
