class NotesController < ApplicationController
  before_action :require_login

  def index
    @notes = current_notes.order(created_at: :desc)
    @note  = Note.new
  end

  def create
    @note = current_notes.new(note_params) # owner_tid and owner_oid come from the session
    if @note.save
      redirect_to notes_path
    else
      @notes = current_notes.order(created_at: :desc)
      render :index, status: :unprocessable_content
    end
  end

  def destroy
    current_notes.find(params[:id]).destroy # another user's note: not found (404)
    redirect_to notes_path, status: :see_other
  end

  private

  # Only the logged-in user's notes. Every query starts here.
  def current_notes
    Note.where(owner_tid: current_user["tid"], owner_oid: current_user["oid"])
  end

  # Only the text is taken from the form, never the owner.
  def note_params
    params.expect(note: [:body])
  end
end
