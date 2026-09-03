class RegistrationsController < Devise::RegistrationsController
  # `edit` (account settings, viewed while already signed in) uses the app's
  # normal layout with header/nav - see app/views/devise/registrations/edit
  # .html.erb. Every other action (new/create/update failures) keeps the
  # centered auth-card layout in layouts/devise.html.erb, which Rails
  # resolves automatically by convention for Devise::* controllers.
  layout "application", only: :edit
end
