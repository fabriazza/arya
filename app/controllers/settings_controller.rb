class SettingsController < ApplicationController
  def show
  end

  def update
    preference = params[:theme_preference]

    if User::THEME_PREFERENCES.include?(preference)
      current_user.update!(theme_preference: preference)
      cookies[:theme_preference] = { value: preference, expires: 1.year, same_site: :lax }
      redirect_to settings_path, notice: "Settings updated."
    else
      redirect_to settings_path, alert: "Invalid theme."
    end
  end
end
