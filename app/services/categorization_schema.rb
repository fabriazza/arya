require "ruby_llm/schema"

# Structured output schema for RubyLLM's `with_schema` (see
# https://github.com/crmne/ruby_llm and its `ruby_llm-schema` companion).
# Mirrors the cloud `memos` columns this feeds (spec section 4).
class CategorizationSchema < RubyLLM::Schema
  string :title, description: "Short, human-friendly title for the memo (a few words)"
  string :category, description: "One of: Work, Personal, Idea, Recipe, Travel, Note, Reminder, Other"
  array :tags do
    string
  end
  string :summary, description: "One-sentence summary of the content"
end
