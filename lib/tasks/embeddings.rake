namespace :embeddings do
  desc "Queue missing memo embeddings using privacy-mode-specific inputs"
  task backfill: :environment do
    BackfillMemoEmbeddingsJob.perform_later
    puts "Queued BackfillMemoEmbeddingsJob"
  end
end
