# frozen_string_literal: true

RSpec.describe "Latest posters in topic lists" do
  fab!(:anna) { Fabricate(:user, username: "anna") }
  fab!(:bob) { Fabricate(:user, username: "bob") }
  fab!(:cia) { Fabricate(:user, username: "cia") }
  fab!(:category)
  fab!(:topic) { Fabricate(:topic, category: category, user: anna) }

  before do
    SiteSetting.keke_latest_posters_enabled = true
    [anna, bob, cia, bob].each { |user| Fabricate(:post, topic: topic, user: user) }
  end

  def latest_posters(topics)
    found = topics.find { |t| t["id"] == topic.id }
    expect(found).to be_present
    found["latest_posters"]&.map { |user| [user["username"], user["post_number"]] }
  end

  def on_front_page
    get "/latest.json"
    expect(response.status).to eq(200)
    latest_posters(response.parsed_body["topic_list"]["topics"])
  end

  it "lists everyone once with their last post, the newest first" do
    expect(on_front_page).to eq([["bob", 4], ["cia", 3], ["anna", 1]])
  end

  it "gives members the same list" do
    sign_in(Fabricate(:user))
    expect(on_front_page).to eq([["bob", 4], ["cia", 3], ["anna", 1]])
  end

  it "tells when each person last wrote" do
    freeze_time
    topic.posts.find_by(post_number: 3).update_columns(created_at: 3.days.ago)

    get "/latest.json"
    found = response.parsed_body["topic_list"]["topics"].find { |t| t["id"] == topic.id }
    cia_wrote = found["latest_posters"].find { |user| user["username"] == "cia" }
    expect(Time.zone.parse(cia_wrote["posted_at"])).to eq_time(3.days.ago)
  end

  it "sends what the theme needs for an avatar" do
    get "/latest.json"
    found = response.parsed_body["topic_list"]["topics"].find { |t| t["id"] == topic.id }
    expect(found["latest_posters"].first).to include(
      "id" => bob.id,
      "username" => "bob",
      "avatar_template" => bob.avatar_template,
    )
  end

  it "leaves out deleted posts" do
    topic.posts.find_by(post_number: 3).trash!
    expect(on_front_page).to eq([["bob", 4], ["anna", 1]])
  end

  it "never reveals who has whispered" do
    Fabricate(:post, topic: topic, user: Fabricate(:admin), post_type: Post.types[:whisper])
    expect(on_front_page).to eq([["bob", 4], ["cia", 3], ["anna", 1]])
  end

  it "sends at most five" do
    writers = Array.new(6) { Fabricate(:user) }
    writers.each { |user| Fabricate(:post, topic: topic, user: user) }
    expect(on_front_page.map(&:first)).to eq(writers.last(5).reverse.map(&:username))
  end

  it "works on the category page" do
    SiteSetting.desktop_category_page_style = "categories_with_featured_topics"
    CategoryFeaturedTopic.feature_topics

    get "/categories.json"
    expect(response.status).to eq(200)
    categories = response.parsed_body["category_list"]["categories"]
    topics = categories.find { |c| c["id"] == category.id }["topics"]
    expect(latest_posters(topics)).to eq([["bob", 4], ["cia", 3], ["anna", 1]])
  end

  it "works in the suggested topics under a topic" do
    other = Fabricate(:post, topic: Fabricate(:topic, category: category)).topic

    get "/t/#{other.id}.json"
    expect(response.status).to eq(200)
    expect(latest_posters(response.parsed_body["suggested_topics"])).to eq(
      [["bob", 4], ["cia", 3], ["anna", 1]],
    )
  end

  it "sends nothing when switched off" do
    SiteSetting.keke_latest_posters_enabled = false
    expect(on_front_page).to eq(nil)
  end

  it "still loads the list if finding the writers fails" do
    Post.stubs(:types).raises(StandardError.new("broken"))
    KekeLatestPosters.add_to([topic])
    Post.unstub(:types)
    expect(topic.keke_latest_posters).to eq(nil)
  end
end
