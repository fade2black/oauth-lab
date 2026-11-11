require "test_helper"

class NotesTest < ActionDispatch::IntegrationTest
  include FakeEntra

  test "the notes page requires a login" do
    get notes_path
    assert_redirected_to root_path
  end

  test "a user sees only that user's own notes" do
    Note.create!(owner_tid: tenant_id, owner_oid: "bob", body: "Bob's secret note")
    log_in_as("alice")

    get notes_path
    assert_response :success
    assert_no_match "Bob&#39;s secret note", response.body
    assert_no_match "Bob's secret note", response.body
  end

  test "a user cannot delete another user's note (IDOR)" do
    bobs_note = Note.create!(owner_tid: tenant_id, owner_oid: "bob", body: "Bob's note")
    log_in_as("alice")

    delete note_path(bobs_note)
    assert_response :not_found
    assert Note.exists?(bobs_note.id)
  end

  test "owner fields sent in the form are ignored (mass assignment)" do
    log_in_as("alice")

    post notes_path, params: { note: { body: "hello", owner_oid: "bob", owner_tid: "another-tenant" } }

    note = Note.find_by!(body: "hello")
    assert_equal "alice", note.owner_oid
    assert_equal tenant_id, note.owner_tid
  end
end
