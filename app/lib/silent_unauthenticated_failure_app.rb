# Suppresses Devise's default "You need to sign in or sign up before
# continuing." flash for the plain "not authenticated yet" case (e.g. the
# native shells' cold-launch hit on the protected root, or any first visit
# with no prior session) - that reads as an error to a user who hasn't
# done anything wrong, just opened the app. Real failures - invalid
# credentials, an actual session timing out mid-use, account locked/
# unconfirmed - still flash normally; this only special-cases warden's
# generic :unauthenticated reason. See Devise::FailureApp#redirect, which
# this overrides.
class SilentUnauthenticatedFailureApp < Devise::FailureApp
  # warden_message is nil for the plain "no session at all" case - Devise's
  # own i18n_message only defaults that to :unauthenticated internally
  # (see Devise::FailureApp#i18n_message), warden_message itself doesn't.
  GENERIC_UNAUTHENTICATED = [nil, :unauthenticated].freeze

  def redirect
    store_location!

    if is_flashing_format? && !GENERIC_UNAUTHENTICATED.include?(warden_message)
      if flash[:timedout] && flash[:alert]
        flash.keep(:timedout)
        flash.keep(:alert)
      else
        flash[:alert] = i18n_message
      end
    end

    redirect_to redirect_url
  end
end
