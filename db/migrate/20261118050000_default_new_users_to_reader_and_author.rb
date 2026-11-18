class DefaultNewUsersToReaderAndAuthor < ActiveRecord::Migration[8.1]
  def change
    change_column_default :users, :roles, from: [ "reader" ], to: [ "reader", "author" ]
  end
end
