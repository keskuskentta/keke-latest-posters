# frozen_string_literal: true

# Finds the people who wrote the latest posts in each topic, the newest first,
# and the number and time of the last post of each. From the time, the theme knows
# who has been active lately, and from the number, who wrote the unread posts.
module ::KekeLatestPosters
  # The theme shows at most this many
  MAX_POSTERS = 5

  # Only this many of a topic's newest posts are looked at
  MAX_POSTS = 100

  QUERY = <<~SQL
    SELECT topics.id AS topic_id, latest.user_id, latest.post_number, latest.posted_at
    FROM topics
    CROSS JOIN LATERAL (
      SELECT
        posts.user_id,
        MAX(posts.post_number) AS post_number,
        MAX(posts.created_at) AS posted_at
      FROM posts
      WHERE posts.topic_id = topics.id
        AND posts.post_number > topics.highest_post_number - :max_posts
        AND posts.post_type IN (:post_types)
        AND posts.deleted_at IS NULL
        AND posts.user_id IS NOT NULL
      GROUP BY posts.user_id
      ORDER BY 2 DESC
      LIMIT :max_posters
    ) latest
    WHERE topics.id IN (:topic_ids)
    ORDER BY latest.post_number DESC
  SQL

  def self.add_to(topics)
    return if topics.blank? || !SiteSetting.keke_latest_posters_enabled

    rows =
      DB.query(
        QUERY,
        topic_ids: topics.map(&:id),
        # Whispers are left out, so their writers are never revealed
        post_types: Post.types.values_at(:regular, :moderator_action),
        max_posts: MAX_POSTS,
        max_posters: MAX_POSTERS,
      )

    users =
      User
        .where(id: rows.map(&:user_id).uniq)
        .select(:id, :username, :name, :uploaded_avatar_id)
        .index_by(&:id)

    posters = rows.select { |row| users[row.user_id] }.group_by(&:topic_id)

    topics.each do |topic|
      topic.keke_latest_posters =
        posters[topic.id]&.map do |row|
          { user: users[row.user_id], post_number: row.post_number, posted_at: row.posted_at }
        end
    end
  rescue StandardError => e
    # The list has to load even if this fails. The theme then uses Discourse's own list.
    Discourse.warn_exception(e, message: "keke-latest-posters: latest posters left out")
  end

  module CategoryListExtension
    def initialize(...)
      super

      topics = categories.flat_map { |c| [c, *c.subcategory_list] }.flat_map(&:displayable_topics)
      KekeLatestPosters.add_to(topics.compact)
    end
  end
end
