module ApplicationHelper
  # Device/Light/Dark - see app/views/settings/show.html.erb. Signed-in
  # users get it from their account (syncs across devices); guests (e.g.
  # on the Devise auth screens, which use a separate controller hierarchy
  # that doesn't inherit ApplicationController - hence this living in a
  # helper, shared with every controller, rather than there) fall back to
  # a cookie so the choice still sticks before login. "device" resolves to
  # the OS/browser preference client-side - see
  # app/views/shared/_theme_script.html.erb.
  def theme_preference
    value = current_user&.theme_preference || cookies[:theme_preference]
    User::THEME_PREFERENCES.include?(value) ? value : "device"
  end
end
