# frozen_string_literal: true

# name: keke-latest-posters
# about: Tells the theme who wrote the latest posts in each topic
# version: 1.0.0
# authors: Keskuskenttä
# url: https://github.com/keskuskentta/keke-latest-posters

enabled_site_setting :keke_latest_posters_enabled

require_relative "lib/keke_latest_posters"

after_initialize do
  # If a Discourse update ever removes these, the plugin does nothing instead of
  # keeping the site from starting.
  hooks_found =
    defined?(ListableTopicSerializer) && defined?(CategoryList) &&
      TopicList.respond_to?(:on_preload)

  if !hooks_found
    Rails.logger.warn("keke-latest-posters: Discourse has changed, the plugin is idle")
    next
  end

  add_to_class(:topic, :keke_latest_posters) { @keke_latest_posters }
  add_to_class(:topic, :keke_latest_posters=) { |posters| @keke_latest_posters = posters }

  # Topic lists and the suggested topics under a topic
  TopicList.on_preload { |topics| KekeLatestPosters.add_to(topics) }

  # The latest topics of each category on the category page
  reloadable_patch { CategoryList.prepend(KekeLatestPosters::CategoryListExtension) }

  add_to_serializer(
    :listable_topic,
    :latest_posters,
    include_condition: -> { object.keke_latest_posters.present? },
  ) do
    object.keke_latest_posters.map do |poster|
      BasicUserSerializer
        .new(poster[:user], scope: scope, root: false)
        .as_json
        .merge(poster.slice(:post_number, :posted_at))
    end
  end
end
