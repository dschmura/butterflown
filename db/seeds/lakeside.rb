require "vips"

# A made-up community to look around in development: Lakeside School, its people in every role and preset,
# and memories of every kind. Planted once; a second run changes nothing. See /docs/developer/screens.
module LakesideSeeds
  SLUG = "lakeside-school".freeze
  PASSWORD = "Lakeside-memories-2026".freeze

  PEOPLE = {
    "Ana" => { last_name: "Ruiz", role: "owner" },
    "Ben" => { last_name: "Okafor", role: "admin" },
    "Cleo" => { last_name: "Park", role: "member", preset: "contributor" },
    "Pat" => { last_name: "Lindqvist", role: "member", preset: "participant" },
    "Dev" => { last_name: "Mehta", role: "member", preset: "reader" },
    "Rosa" => { last_name: "Alvarez", role: "viewer" },
    "Sam" => { last_name: "Whitfield", role: "member", preset: "contributor" }
  }.freeze

  module_function

  def email_for(first_name) = "#{first_name.downcase}@lakeside.test"

  def plant!
    owner = person("Ana", **PEOPLE["Ana"].slice(:last_name))
    community = Workspace.find_by(slug: SLUG) || Workspace.create_owned(
      { name: "Lakeside School", slug: SLUG, max_members: 50, primary_color: 160, anonymous_posting: true }, owner: owner
    ).tap(&:save!)
    people = PEOPLE.to_h { |first_name, attrs| [ first_name, member(community, first_name, **attrs) ] }
    return if Memory.where(workspace: community).exists?

    remember(community, people)
    community.memberships.find_by!(user: people["Sam"]).leave!
  end

  def member(community, first_name, last_name:, role:, preset: nil)
    user = person(first_name, last_name: last_name)
    community.memberships.find_or_create_by!(user: user) do |membership|
      membership.role = Role.system_default!(role)
      membership.preset = preset
    end
    user
  end

  def person(first_name, last_name:)
    user = User.find_or_create_by!(email_address: email_for(first_name)) do |new_user|
      new_user.first_name = first_name
      new_user.last_name = last_name
      new_user.password = PASSWORD
      new_user.password_confirmation = PASSWORD
      new_user.onboarded_at = Time.current
      new_user.passkey_prompt_seen_at = Time.current
    end
    user.authentications.find_or_create_by!(provider: "email") { |auth| auth.verified_at = Time.current }
    user
  end

  def remember(community, people)
    ana, ben, cleo, pat, sam = people.values_at("Ana", "Ben", "Cleo", "Pat", "Sam")

    frozen_lake = post(community, ana, "community", "The winter the lake froze solid, we walked all the way to the island. " \
      "Mr. Hale made us go in pairs and count off every ten minutes. I had never heard the ice sing before.",
      photo: { alt_text: "A frozen lake under a pale winter sky, the far shore a dark line of pines", body: "From the boathouse steps" },
      title: "The winter the lake froze", happened: "1987-24~", place: "The boathouse")
    fog = frozen_lake.add_reflection(by: ben, body: "I was one of the pairs. What I remember is the fog coming off the ice " \
      "on the way back, and how quiet everyone got.")
    Comment.create!(commentable: frozen_lake, author: cleo, body: "I'd forgotten the counting off. Thank you for this.")
    Comment.create!(commentable: fog, author: pat, body: "The quiet was the best part.")

    regatta = post(community, ben, "community", "Regatta day, our last spring. We came in fourth and celebrated like we'd won.",
      photo: { alt_text: "Two canoes pulled up on a pebble beach at dawn", body: "The north shore, before the start",
               taken_on: "May 1997", place: "The north shore", share_details: true })
    regatta.resources.first.mention(by: ben, person: cleo).approve!

    porch = post(community, cleo, "community", "The three of us on the porch of Birch House, the night before graduation.")
    porch.resources.first.mention(by: cleo, person: ben).approve!

    post(community, cleo, "community", "Some of what happened in the dorms that year still sits with me. I'm writing it " \
      "down here because I think I'm not the only one.", anonymous: true, content_warning: "Bullying")

    shared = post(community, pat, "specific_people", "A letter I never sent to the music room.")
    MemoryAccess.create!(memory: shared, user: ana)

    post(community, ana, "only_me", "A draft I'm not ready to share yet: the day the chapel bell cracked.")
    post(community, sam, "community", "My first night, someone left a lamp on in the common room for me. I never found out who.")
  end

  def post(community, author, visibility, body, photo: nil, **attrs)
    warning = attrs.delete(:content_warning)
    resources = [ { kind: "written_reflection", body: body, content_warning: warning } ]
    resources << photo.merge(kind: "photo", photo: picture) if photo
    community.post_memory(author: author, resources: resources, visibility: visibility, **attrs).tap(&:save!)
  end

  # A soft sky-over-water gradient, made here so no image file ships with the repo.
  def picture
    height = 600
    shade = Vips::Image.xyz(900, height)[1] / height
    sky = [ 222, 230, 236 ]
    water = [ 74, 96, 110 ]
    bands = sky.zip(water).map { |top, bottom| (shade * (bottom - top)) + top }
    image = bands.first.bandjoin(bands.drop(1)).cast(:uchar)
    { io: StringIO.new(image.jpegsave_buffer(Q: 85)), filename: "lakeside.jpg", content_type: "image/jpeg" }
  end
end
