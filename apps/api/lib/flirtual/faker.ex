defmodule Flirtual.Faker do
  use Flirtual.Logger, :faker

  alias Flirtual.LegacyShortUUID
  alias Flirtual.User.Profile.Image
  alias Flirtual.User.Profile.LikesAndPasses
  alias Flirtual.User.Profile.Prospect
  alias Flirtual.User
  alias Flirtual.Accounts
  alias Flirtual.Matchmaking
  alias Flirtual.Profiles
  alias Flirtual.Users
  alias Flirtual.Repo

  alias Flirtual.Data.{
    Country,
    Game,
    Gender,
    Interest,
    Kink,
    Language,
    Platform,
    Relationship,
    Sexuality
  }

  import Ecto.Changeset
  import Ecto.Query
  import Flirtual.Utilities

  @custom_interests [
    "Aquascaping",
    "Archery",
    "Astrophotography",
    "Axe Throwing",
    "Beatboxing",
    "Beekeeping",
    "Blacksmithing",
    "Bonsai",
    "Bookbinding",
    "Calligraphy",
    "Carnivorous Plants",
    "Conlangs",
    "Contact Juggling",
    "Esperanto",
    "Falconry",
    "Fermentation",
    "Fire Dancing",
    "Foraging",
    "Fossil Hunting",
    "Geocaching",
    "Glassblowing",
    "Ham Radio",
    "Homebrewing",
    "Letterpress",
    "Lockpicking",
    "Magnet Fishing",
    "Marquetry",
    "Metal Detecting",
    "Morse Code",
    "Mycology",
    "Neon Bending",
    "Origami",
    "Overtone Singing",
    "Parkour",
    "Planespotting",
    "Poi Spinning",
    "Rockhounding",
    "Shortwave",
    "Slacklining",
    "Speedcubing",
    "Storm Chasing",
    "Sword Fighting",
    "Terrariums",
    "Throat Singing",
    "Trainspotting",
    "Urban Exploration",
    "Whittling"
  ]

  @image_endpoints [
    "https://nekos.life/api/v2/img/goose",
    "https://nekos.life/api/v2/img/lizard",
    "https://nekos.life/api/v2/img/meow",
    "https://nekos.life/api/v2/img/neko"
  ]

  def create_user(options \\ []) do
    {image_source, image_pool} =
      Keyword.get(options, :images) || {:new, download_images(Enum.random(1..3))}

    images_to_use =
      if image_pool == [],
        do: [],
        else: Enum.take_random(image_pool, Enum.random(1..min(8, length(image_pool))))

    now =
      DateTime.utc_now()
      |> DateTime.truncate(:second)

    born_at = Faker.Date.between(get_years_ago(18), Date.from_iso8601!("1980-01-01"))

    slug = Faker.Internet.user_name() |> Recase.to_snake() |> String.slice(0..19)
    email = (slug |> Recase.to_dot()) <> "@example.com"
    display_name = slug |> Recase.to_title() |> String.split(" ") |> List.first()

    genders = Gender.all()
    simple_genders = genders |> Enum.filter(&(&1.simple === true))
    sexualities = Sexuality.all()
    kinks = Kink.all()
    games = Game.all()
    platforms = Platform.all()
    interests = Interest.all()

    Repo.transaction(fn ->
      with {:ok, user} <-
             Users.create(
               %{
                 email: email,
                 password: :crypto.strong_rand_bytes(24) |> Base.url_encode64(),
                 service_agreement: true,
                 notifications: false
               },
               captcha: false,
               email_confirmed: true
             ),
           {:ok, user} <-
             change(user, %{
               slug: slug,
               born_at: born_at,
               active_at: now
             })
             |> Repo.update(),
           {:ok, _} <-
             Accounts.update_preferences(
               Ash.get!(Accounts.Preferences, user.id, authorize?: false),
               %{
                 nsfw: Enum.random([true, false]),
                 theme: Ecto.Enum.values(Flirtual.User.Preferences, :theme) |> Enum.random()
               },
               authorize?: false
             ),
           {:ok, _} <-
             if(Enum.random(1..4) === 1,
               do:
                 Accounts.update_privacy(
                   Ash.get!(Accounts.Privacy, user.id, authorize?: false),
                   %{
                     personality: Enum.random(User.Preferences.Privacy.get_possible_values()),
                     connections: Enum.random(User.Preferences.Privacy.get_possible_values()),
                     sexuality: Enum.random(User.Preferences.Privacy.get_possible_values()),
                     country: Enum.random(User.Preferences.Privacy.get_possible_values()),
                     kinks: Enum.random(User.Preferences.Privacy.get_possible_values()),
                     analytics: Enum.random([true, false])
                   },
                   authorize?: false
                 ),
               else: {:ok, nil}
             ),
           {:ok, _} <-
             Accounts.update_email_notifications(
               Ash.get!(Accounts.EmailNotifications, user.id, authorize?: false),
               [:matches, :messages, :likes, :reminders, :newsletter] |> Map.new(&{&1, false}),
               authorize?: false
             ),
           {:ok, _} <-
             Accounts.update_push_notifications(
               Ash.get!(Accounts.PushNotifications, user.id, authorize?: false),
               [:matches, :messages, :likes, :reminders, :newsletter]
               |> Map.new(&{&1, Enum.random([true, false])}),
               authorize?: false
             ),
           profile = Profiles.get_profile!(user.id, authorize?: false),
           {:ok, profile} <-
             Profiles.update_profile(
               profile,
               %{
                 display_name: display_name,
                 biography: generate_biography(display_name),
                 relationship_types: random_n_of(0..4, Relationship.ids()),
                 new: Enum.random([true, false, nil]),
                 country:
                   if(Enum.random(1..10) === 1,
                     do: nil,
                     else:
                       if(Enum.random(1..2) === 1,
                         do: "us",
                         else: Enum.random(Country.ids())
                       )
                   ),
                 domsub: Enum.random([nil, :dominant, :submissive, :switch]),
                 monopoly: Enum.random([nil, :monogamous, :nonmonogamous]),
                 languages:
                   if(Enum.random(1..5) === 1,
                     do: random_n_of(1..3, Language.ids()),
                     else: [
                       "en" | random_n_of(0..2, Language.ids() -- ["en"])
                     ]
                   ),
                 custom_interests: random_n_of(0..3, @custom_interests),
                 genders: random_gender_ids(genders),
                 sexualities: random_n_of(0..3, sexualities |> Enum.map(& &1.id)),
                 kinks: random_n_of(0..8, kinks |> Enum.map(& &1.id)),
                 games: random_n_of(1..5, games |> Enum.map(& &1.id)),
                 platforms:
                   if(Enum.random(1..2) === 1,
                     do: [
                       "meta_quest" | random_n_of(0..7, platforms |> Enum.map(& &1.id))
                     ],
                     else: random_n_of(1..8, platforms |> Enum.map(& &1.id))
                   ),
                 interests: random_n_of(2..7, interests |> Enum.map(& &1.id))
               },
               authorize?: false
             ),
           {:ok, profile} <-
             if(Enum.random(1..5) === 1,
               do: {:ok, profile},
               else:
                 Profiles.update_personality(
                   profile,
                   %{
                     question0: Enum.random([true, false, nil]),
                     question1: Enum.random([true, false, nil]),
                     question2: Enum.random([true, false, nil]),
                     question3: Enum.random([true, false, nil]),
                     question4: Enum.random([true, false, nil]),
                     question5: Enum.random([true, false, nil]),
                     question6: Enum.random([true, false, nil]),
                     question7: Enum.random([true, false, nil]),
                     question8: Enum.random([true, false, nil])
                   },
                   authorize?: false
                 )
             ),
           agemin <-
             if(Enum.random(1..2) == 1,
               do: 18 + Enum.min([Enum.random(0..30), Enum.random(0..30)]),
               else: nil
             ),
           agemax <-
             if(agemin && Enum.random(1..2) == 1,
               do: max(99 - Enum.min([Enum.random(0..30), Enum.random(0..30)]), agemin + 1),
               else: nil
             ),
           {:ok, _} <-
             Profiles.ProfilePreferences
             |> Ash.get!(profile.user_id, authorize?: false)
             |> Profiles.update_preferences(
               %{
                 agemin: agemin,
                 agemax: agemax,
                 genders: random_n_of(1..3, simple_genders |> Enum.map(& &1.id))
               },
               authorize?: false
             ),
           {:ok, _} <-
             create_profile_images(user.profile, image_source, images_to_use, now),
           user <- Flirtual.Users.get(user.id),
           {:ok, user} <- User.update_status(user) do
        log(:info, ["create-user"], user.id)
        user
      else
        {:error, reason} ->
          log(:error, ["create-user"], inspect(reason))
          Repo.rollback(reason)

        reason ->
          log(:error, ["create-user"], inspect(reason))
          Repo.rollback(reason)
      end
    end)
  end

  def create_users(n, opts \\ []) do
    reuse_images = Keyword.get(opts, :reuse_images, false)

    images =
      if reuse_images do
        {:copy,
         Image
         |> where([image], not is_nil(image.external_id) and is_nil(image.suspended_url))
         |> Repo.all()
         |> Enum.shuffle()
         |> Enum.map(
           &%{
             original_file: &1.original_file,
             external_id: &1.external_id,
             blur_id: &1.blur_id
           }
         )}
      else
        {:new, download_images(max(div(n, 4), 10))}
      end

    Enum.map(1..n, fn _ ->
      create_user(images: images)
    end)
  end

  def async_create_users(n, process_count \\ 3) do
    per_process = div(n, process_count)
    remainder = rem(n, process_count)

    Enum.map(0..(process_count - 1), fn i ->
      count = if i < remainder, do: per_process + 1, else: per_process

      spawn(fn ->
        create_users(count, reuse_images: true)
      end)
    end)
  end

  defp random_n_of(range, list) do
    Enum.shuffle(list) |> Enum.take(Enum.random(range))
  end

  defp random_gender_ids(genders) do
    picked =
      case Enum.random(1..4) do
        1 ->
          ["man"]

        2 ->
          ["woman"]

        3 ->
          [
            genders |> Flirtual.User.Profile.reject_pronouns() |> Enum.random() |> Map.fetch!(:id)
            | random_n_of(0..3, genders |> Enum.map(& &1.id))
          ]
          |> Enum.uniq()

        4 ->
          [
            Enum.random(["man", "woman"])
            | random_n_of(
                1..3,
                genders
                |> Enum.reject(&(&1.id in ["man", "woman"]))
                |> Enum.map(& &1.id)
              )
          ]
      end

    genders_by_id = Map.new(genders, &{&1.id, &1})

    Enum.reduce(picked, [], fn id, kept ->
      conflicts = List.wrap(genders_by_id[id].conflicts)
      if Enum.any?(conflicts, &(&1 in kept)), do: kept, else: [id | kept]
    end)
  end

  defp create_profile_images(profile, :new, image_data, _now) do
    file_ids =
      image_data
      |> Enum.flat_map(fn data ->
        case upload_image(data) do
          {:ok, id} -> [id]
          {:error, _} -> []
        end
      end)

    if file_ids == [] do
      {:ok, []}
    else
      Flirtual.Media.Image
      |> Ash.ActionInput.for_action(
        :set_profile_images,
        %{images: Enum.map(file_ids, &%{original_file: &1})},
        actor: Flirtual.Users.get(profile.user_id)
      )
      |> Ash.run_action()
    end
  end

  defp create_profile_images(profile, :copy, source_images, now) do
    images =
      source_images
      |> Enum.flat_map(fn img ->
        # original_file is unique per row, so copy the object.
        # external_id/blur_id can stay shared.
        case copy_image(img.original_file) do
          {:ok, original_file} -> [%{img | original_file: original_file}]
          {:error, _} -> []
        end
      end)
      |> Enum.with_index()
      |> Enum.map(fn {img, idx} ->
        %{
          id: LegacyShortUUID.generate(),
          profile_id: profile.user_id,
          original_file: img.original_file,
          external_id: img.external_id,
          blur_id: img.blur_id,
          order: idx,
          created_at: now,
          updated_at: now
        }
      end)

    {count, _} = Repo.insert_all(Image, images)
    {:ok, count}
  end

  defp generate_biography(display_name) do
    base_bio =
      "<p>Hey, I'm #{display_name} from #{Faker.Pokemon.location()}! " <>
        "I'm a #{Faker.Person.title()} at #{Faker.Company.name()} and " <>
        "my favorite Pokemon is #{Faker.Pokemon.name()}.</p>" <>
        "<p><br /></p>" <>
        "<p>#{Faker.Lorem.Shakespeare.romeo_and_juliet()} " <>
        "#{Faker.Lorem.Shakespeare.hamlet()} " <>
        "#{Faker.StarWars.quote()}</p>"

    if Enum.random(1..4) == 1 do
      base_bio <> "<p><br /></p><p>#{Faker.String.naughty()}</p>"
    else
      base_bio
    end
  end

  defp download_images(count) do
    1..count
    |> Enum.flat_map(fn _ ->
      case get_random_image() do
        {:ok, image_data} -> [image_data]
        {:error, _} -> []
      end
    end)
  end

  defp get_random_image do
    api_url = Enum.random(@image_endpoints)

    with {:ok, %Req.Response{status: 200, body: body}} <-
           Req.request(
             method: :get,
             url: api_url,
             decode_body: false,
             retry: false,
             finch: [name: Flirtual.Finch]
           ),
         {:ok, %{"url" => image_url}} <- Jason.decode(body),
         {:ok, %Req.Response{status: 200, body: image_data}} <-
           Req.request(
             method: :get,
             url: image_url,
             decode_body: false,
             retry: false,
             finch: [name: Flirtual.Finch]
           ) do
      {:ok, image_data}
    else
      {:ok, %Req.Response{status: status}} ->
        log(:error, ["get-random-image"], "Failed with status #{status}")
        {:error, :fetch_failed}

      {:error, reason} ->
        log(:error, ["get-random-image"], inspect(reason))
        {:error, reason}
    end
  end

  # sobelow_skip ["Traversal.FileModule"]
  defp upload_image(image_data) do
    id = Ecto.UUID.generate()

    if Application.get_env(:flirtual, :local_uploads?) do
      uploads_dir = Application.fetch_env!(:flirtual, :local_uploads_dir)
      File.mkdir_p!(uploads_dir)
      File.write!(Path.join(uploads_dir, id), image_data)
      {:ok, id}
    else
      case ExAws.S3.put_object(uploads_bucket(), id, image_data, content_type: "image/jpeg")
           |> ExAws.request() do
        {:ok, _} ->
          {:ok, id}

        {:error, reason} ->
          log(:error, ["upload-image"], inspect(reason))
          {:error, reason}
      end
    end
  end

  # sobelow_skip ["Traversal.FileModule"]
  defp copy_image(original_file) do
    id = Ecto.UUID.generate()

    if Application.get_env(:flirtual, :local_uploads?) do
      uploads_dir = Application.fetch_env!(:flirtual, :local_uploads_dir)

      case File.read(Path.join(uploads_dir, original_file)) do
        {:ok, image_data} ->
          File.write!(Path.join(uploads_dir, id), image_data)
          {:ok, id}

        {:error, reason} ->
          log(:error, ["copy-image"], inspect(reason))
          {:error, reason}
      end
    else
      bucket = uploads_bucket()

      case ExAws.S3.put_object_copy(bucket, id, bucket, original_file) |> ExAws.request() do
        {:ok, _} ->
          {:ok, id}

        {:error, reason} ->
          log(:error, ["copy-image"], inspect(reason))
          {:error, reason}
      end
    end
  end

  defp uploads_bucket, do: Application.fetch_env!(:flirtual, :buckets).content_uploads

  def create_likes_passes(options) do
    profile_id = Keyword.get(options, :profile_id)
    target_id = Keyword.get(options, :target_id)
    count = Keyword.get(options, :count)
    action_type = Keyword.get(options, :type)

    if is_nil(profile_id) == is_nil(target_id) do
      raise ArgumentError, "Must provide exactly one of :profile_id or :target_id"
    end

    existing_subquery =
      if target_id do
        LikesAndPasses
        |> where([lp], lp.target_id == ^target_id)
        |> select([lp], lp.profile_id)
      else
        LikesAndPasses
        |> where([lp], lp.profile_id == ^profile_id)
        |> select([lp], lp.target_id)
      end

    query =
      User
      |> where([u], not is_nil(u.email_confirmed_at))
      |> where([u], like(u.email, "%@example.com"))
      |> where([u], u.id not in subquery(existing_subquery))
      |> order_by(fragment("RANDOM()"))
      |> select([u], u.id)

    query = if count, do: limit(query, ^count), else: query

    fake_profiles = Repo.all(query)

    now = DateTime.utc_now() |> DateTime.truncate(:second)

    entries =
      Enum.map(fake_profiles, fn fake_id ->
        {type, kind} = resolve_like_pass_type(action_type)

        if profile_id do
          %{
            profile_id: profile_id,
            target_id: fake_id,
            type: type,
            kind: kind,
            created_at: now
          }
        else
          %{
            profile_id: fake_id,
            target_id: target_id,
            type: type,
            kind: kind,
            created_at: now
          }
        end
      end)

    {inserted, _} = Repo.insert_all(LikesAndPasses, entries, on_conflict: :nothing)

    Enum.each(entries, fn entry ->
      Prospect
      |> where(profile_id: ^entry.profile_id, target_id: ^entry.target_id)
      |> Repo.update_all(set: [completed_at: DateTime.utc_now()])
    end)

    matches =
      entries
      |> Enum.filter(&(&1.type == :like))
      |> Enum.map(fn entry ->
        opposite =
          LikesAndPasses
          |> where(
            profile_id: ^entry.target_id,
            target_id: ^entry.profile_id,
            type: :like
          )
          |> limit(1)
          |> Repo.one()

        if opposite do
          user_a = Flirtual.Users.get(entry.profile_id)
          user_b = Flirtual.Users.get(entry.target_id)
          match_kind = Matchmaking.reduce_kind(entry.kind, opposite.kind)

          case Matchmaking.create_match_conversation(user_a, user_b, match_kind) do
            {:ok, _} -> 1
            _ -> 0
          end
        else
          0
        end
      end)
      |> Enum.sum()

    log(:info, ["create-likes-passes"], "Created #{inserted} likes/passes, #{matches} matches")
    %{inserted: inserted, matches: matches}
  end

  defp resolve_like_pass_type(nil),
    do: resolve_like_pass_type(Enum.random([:love, :friend, :pass]))

  defp resolve_like_pass_type(:love), do: {:like, :love}
  defp resolve_like_pass_type(:friend), do: {:like, :friend}
  defp resolve_like_pass_type(:pass), do: {:pass, :love}
end
