require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "new users are not admins by default" do
    user = User.new(email: "new@example.com", password: "password123")

    assert_not user.admin?
  end
end
