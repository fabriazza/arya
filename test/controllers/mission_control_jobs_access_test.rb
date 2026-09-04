require "test_helper"

class MissionControlJobsAccessTest < ActionDispatch::IntegrationTest
  test "guest is redirected to Devise sign in" do
    get "/jobs"

    assert_redirected_to new_user_session_path
  end

  test "signed-in non-admin receives not found" do
    sign_in users(:one)

    get "/jobs"

    assert_response :not_found
  end

  test "signed-in admin can open dashboard" do
    sign_in users(:admin)

    get "/jobs"

    assert_response :success
    assert_select "title", /Mission control/
  end

  test "registration parameters cannot grant admin access" do
    assert_difference("User.count", 1) do
      post user_registration_path, params: {
        user: {
          email: "new-user@example.com",
          password: "password123",
          password_confirmation: "password123",
          admin: true
        }
      }
    end

    assert_not User.find_by!(email: "new-user@example.com").admin?
  end
end
