Rails.application.routes.draw do
  devise_for :users, controllers: { registrations: "registrations" }
  mount MissionControl::Jobs::Engine, at: "/jobs"
  resource :settings, only: %i[show update]
  get "search", to: "search#index", as: :search
  get "search/results", to: "search#results", as: :search_results
  post "search/transcribe", to: "search#transcribe", as: :search_transcribe
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  resources :memos, only: %i[index show new create edit update destroy] do
    get :sync, on: :collection
    post :prepare_transition, on: :member
    post :prepare_transitions, on: :collection
  end

  # These endpoints authenticate with one-time, memo-scoped bearer credentials
  # issued by `prepare_transition`; native clients never need Rails cookies.
  post "privacy_transitions/to_cloud", to: "privacy_transitions#to_cloud"
  post "privacy_transitions/to_local_manifest", to: "privacy_transitions#to_local_manifest"
  post "privacy_transitions/finalize_to_local", to: "privacy_transitions#finalize_to_local"

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Defines the root path route ("/")
  root "memos#index"
end
