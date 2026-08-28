class MemosController < ApplicationController
  before_action :set_memo, only: %i[show]

  def index
    @memos = current_user.memos.order(created_at: :desc)
  end

  def show
  end

  def new
    @memo = current_user.memos.build(privacy_mode: :cloud, content_type: :voice)
  end

  def create
    @memo = current_user.memos.build(memo_params)

    respond_to do |format|
      if @memo.save
        attach_content(@memo)
        format.html { redirect_to @memo, notice: "Memo was successfully created." }
        format.turbo_stream
      else
        format.html { render :new, status: :unprocessable_entity }
      end
    end
  end

  private

  def set_memo
    @memo = current_user.memos.find(params[:id])
  end

  def memo_params
    params.expect(
      memo: [
        :title, :category, :summary, :privacy_mode, :content_type, :text_content,
        tags: [], link_urls: []
      ]
    )
  end

  # Cloud mode: attaches the uploaded file(s) via Active Storage.
  # Local mode ("Full Privacy"): intentionally a no-op here — the recorder
  # controller does not upload raw content for local-mode memos; the file
  # is expected to stay on the device (native bridge work is Phase 4/5).
  def attach_content(memo)
    return unless memo.cloud?

    memo.audio.attach(params[:memo][:audio]) if params.dig(:memo, :audio).present?
    memo.images.attach(params[:memo][:images]) if params.dig(:memo, :images).present?
    memo.documents.attach(params[:memo][:documents]) if params.dig(:memo, :documents).present?
    memo.refresh_attachment_urls
  end
end
