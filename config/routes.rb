Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  root "home#index"

  post   "login"         => "sessions#create",   as: :login
  get    "auth/callback" => "sessions#callback", as: :auth_callback
  delete "logout"        => "sessions#destroy",  as: :logout
  get    "dashboard"     => "dashboard#show",    as: :dashboard
  get    "search"        => "search#index",      as: :search

  resources :posts do
    member do
      patch :publish
    end
    resources :comments, only: %i[create]
  end

  resources :comments, only: %i[edit update destroy]

  post "oauth/token", to: "oauth_tokens#create"

  namespace :api do
    resources :posts, only: %i[index show]
  end

  namespace :admin do
    resources :users, only: %i[index edit update]
    resources :api_clients, only: %i[index new create] do
      member do
        patch :rotate
        patch :revoke
      end
    end
  end
end
