class ChangeUserRoleToRoles < ActiveRecord::Migration[8.1]
  def up
    add_column :users, :roles, :string, array: true, null: false, default: [ "reader" ]
    execute "UPDATE users SET roles = ARRAY[role]"
    remove_column :users, :role
  end

  def down
    add_column :users, :role, :string
    execute "UPDATE users SET role = roles[1]"
    change_column_null :users, :role, false
    remove_column :users, :roles
  end
end
