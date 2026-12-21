# App Store screenshots

Screenshots are taken in the simulator against the mock service, with a catalog of real films that are in the public
domain or under Creative Commons licences, so their artwork can be shown.

## Running the screenshot catalog

Pass these launch arguments (in the scheme's **Run → Arguments**, or with `xcrun simctl launch`):

```
-UseMockService
-MockScreenshotCatalog YES
-MockArtworkDirectory /absolute/path/to/Screenshots/Artwork
```

`-MockScreenshotCatalog YES` swaps the made-up catalog for the one in
`HolmeTheater/Services/MockMediaService+ScreenshotCatalog.swift`. `-MockArtworkDirectory` points the mock at the
pictures in `Artwork/`. They're read straight from this folder, which only a simulator can do, so they never ship in
the app. A picture that's missing falls back to drawn artwork (or, for an episode, the show's backdrop).

Turn the seasonal theme off first (**Account → Themes**), unless a screenshot is meant to show it.

`Artwork/` file names are `<item id>-<shape>.jpg`, where the shape is `poster` (2:3), `backdrop` (16:9), `still`
(16:9, for episodes) or `portrait` (square, for people). Item IDs are the mock's: `movie-1` is the first film in the
catalog, `series-2-s1e3` is the second show's third episode, and so on.

## Provenance and licensing

Every picture in `Artwork/` is from Wikimedia Commons and is either in the public domain or under a Creative Commons
licence that allows redistribution (CC0, CC BY 2.5, 3.0 or 4.0). The table below gives each file's source, author and
licence. Nothing here is original to this project, and none of it is covered by the project's own licence: reuse follows
each file's licence. If you add artwork, add its row to the table, and only use a picture you may redistribute.

These images are large and stay in git history for good, so add only what a screenshot needs. If the folder keeps
growing, consider Git LFS or hosting the pictures outside the repository.

## Credits

The Creative Commons Attribution licences require credit. Something like this in the App Store description covers it:

> Screenshots show Spring, Cosmos Laundromat, Sintel, Tears of Steel, Big Buck Bunny, Elephants Dream and Caminandes
> by Blender Studio (CC BY), and public-domain films and serials by Fritz Lang, F. W. Murnau, Robert Wiene, Rupert Julian,
> Charlie Chaplin, Buster Keaton, Georges Méliès and Louis Feuillade.

| Artwork | Source | Author | Licence |
|---|---|---|---|
| `movie-3-poster` | [Sintel poster.jpg](https://commons.wikimedia.org/wiki/File:Sintel_poster.jpg) | (c) copyright Blender Foundation / durian.blender.org | CC BY 3.0 |
| `movie-3-backdrop` | [Durian - Sintel-wallpaper-sintel.jpg](https://commons.wikimedia.org/wiki/File:Durian_-_Sintel-wallpaper-sintel.jpg) | David REVOY | CC BY 3.0 |
| `movie-2-poster` | [CosmosLaundromatPoster.jpg](https://commons.wikimedia.org/wiki/File:CosmosLaundromatPoster.jpg) | Andy Goralczyk and the Blender Foundation | CC BY 4.0 |
| `movie-2-backdrop` | [Franck the caterpillar.jpg](https://commons.wikimedia.org/wiki/File:Franck_the_caterpillar.jpg) | Blender Foundation | CC BY 4.0 |
| `movie-1-poster` | [Spring2019PillarPosterBlender.jpg](https://commons.wikimedia.org/wiki/File:Spring2019PillarPosterBlender.jpg) | Francesco Siddi | CC BY 4.0 |
| `movie-1-backdrop` | [Blender Open Movie - Spring (2019).png](https://commons.wikimedia.org/wiki/File:Blender_Open_Movie_-_Spring_(2019).png) | Alexandru.rosu | CC0 |
| `movie-4-poster` | [Boris Bilinski - Filmplakat für Metropolis restored.jpg](https://commons.wikimedia.org/wiki/File:Boris_Bilinski_-_Filmplakat_f%C3%BCr_Metropolis_restored.jpg) | Boris Bilinsky | Public domain |
| `movie-4-backdrop` | [1927 Boris Bilinski (1900-1948) Plakat für den Film Metropolis, Staatliche Museen zu Berlin.jpg](https://commons.wikimedia.org/wiki/File:1927_Boris_Bilinski_(1900-1948)_Plakat_f%C3%BCr_den_Film_Metropolis,_Staatliche_Museen_zu_Berlin.jpg) | Boris Konstantinovitch Bilinsky (1900–1948) | Public domain |
| `movie-5-poster` | [Tos-poster.png](https://commons.wikimedia.org/wiki/File:Tos-poster.png) | (CC) Blender Foundation / Project Mango | CC BY 3.0 |
| `movie-5-backdrop` | [Tears of Steel frame 01 2a.jpg](https://commons.wikimedia.org/wiki/File:Tears_of_Steel_frame_01_2a.jpg) | (CC) Blender Foundation / Project Mango | CC BY 3.0 |
| `movie-6-poster` | [Buster Keaton in The General; poster.jpg](https://commons.wikimedia.org/wiki/File:Buster_Keaton_in_The_General;_poster.jpg) | Unknown | Public domain |
| `movie-6-backdrop` | [Buster Keaton on the cow-catcher in The General.jpg](https://commons.wikimedia.org/wiki/File:Buster_Keaton_on_the_cow-catcher_in_The_General.jpg) | Buster Keaton Productions | Public domain |
| `movie-7-poster` | [Big buck bunny poster big.jpg](https://commons.wikimedia.org/wiki/File:Big_buck_bunny_poster_big.jpg) | (c) copyright Blender Foundation / peach.blender.org | CC BY 3.0 |
| `movie-7-backdrop` | [Big.Buck.Bunny.-.Landscape.png](https://commons.wikimedia.org/wiki/File:Big.Buck.Bunny.-.Landscape.png) | Blender Foundation (film); screenshot by Commons user Church of emacs | CC BY 3.0 |
| `movie-8-poster`, `movie-8-backdrop` | [Melies color Voyage dans la lune.jpg](https://commons.wikimedia.org/wiki/File:Melies_color_Voyage_dans_la_lune.jpg) | Georges Méliès | Public domain |
| `movie-9-poster` | [ElephantsDreamPoster.jpg](https://commons.wikimedia.org/wiki/File:ElephantsDreamPoster.jpg) | Bassam Kurdali, Andy Goralczyk, and the Blender Foundation | CC BY 4.0 |
| `movie-9-backdrop` | [Elephants Dream - Emo and Proog.png](https://commons.wikimedia.org/wiki/File:Elephants_Dream_-_Emo_and_Proog.png) | Ton Roosendaal et al. | CC BY 2.5 |
| `series-1-poster` | [Blender Foundation - Caminandes - Episode 3 - Llamigos - Koro and Oti share more food to eat at night.png](https://commons.wikimedia.org/wiki/File:Blender_Foundation_-_Caminandes_-_Episode_3_-_Llamigos_-_Koro_and_Oti_share_more_food_to_eat_at_night.png) | Blender Foundation | CC BY 4.0 |
| `series-1-backdrop` | [Blender Foundation - Caminandes - Episode 3 - Llamigos - Riding mine cart with Koro and Oti while carrying a red grape.png](https://commons.wikimedia.org/wiki/File:Blender_Foundation_-_Caminandes_-_Episode_3_-_Llamigos_-_Riding_mine_cart_with_Koro_and_Oti_while_carrying_a_red_grape.png) | Blender Foundation | CC BY 4.0 |
| `series-1-s1e1-still` | [Pablo Vazquez - Caminandes - Episode 1 - Llama Drama - Cover thumbnail.png](https://commons.wikimedia.org/wiki/File:Pablo_Vazquez_-_Caminandes_-_Episode_1_-_Llama_Drama_-_Cover_thumbnail.png) | Pablo Vazquez, Beorn Leonard, Francesco Siddi | CC BY 3.0 |
| `series-1-s1e2-still` | [Blender Foundation - Caminandes - Episode 2 - Gran Dillama - Cover thumbnail.png](https://commons.wikimedia.org/wiki/File:Blender_Foundation_-_Caminandes_-_Episode_2_-_Gran_Dillama_-_Cover_thumbnail.png) | Blender Foundation | CC BY 3.0 |
| `series-1-s1e3-still` | [Blender Foundation - Caminandes - Episode 3 - Llamigos - Cover thumbnail.png](https://commons.wikimedia.org/wiki/File:Blender_Foundation_-_Caminandes_-_Episode_3_-_Llamigos_-_Cover_thumbnail.png) | Blender Foundation | CC BY 4.0 |
| `series-2-poster` | [Les Vampires - Irma Vep (Musidora).jpg](https://commons.wikimedia.org/wiki/File:Les_Vampires_-_Irma_Vep_(Musidora).jpg) | Unknown | Public domain |
| `series-2-backdrop` | [Musidora in Les Vampires.jpg](https://commons.wikimedia.org/wiki/File:Musidora_in_Les_Vampires.jpg) | Unknown | Public domain |
| `series-2-s1e1-still` | [Les Vampires - La tête coupée.jpg](https://commons.wikimedia.org/wiki/File:Les_Vampires_-_La_t%C3%AAte_coup%C3%A9e.jpg) | Louis Feuillade, George Meirs | Public domain |
| `series-2-s1e2-still` | [Les Vampires - Louis Feuillade - Gaumont.png](https://commons.wikimedia.org/wiki/File:Les_Vampires_-_Louis_Feuillade_-_Gaumont.png) | Unknown | Public domain |
| `series-2-s1e3-still` | [Musidora - Irma Vep - Les Vampires.jpg](https://commons.wikimedia.org/wiki/File:Musidora_-_Irma_Vep_-_Les_Vampires.jpg) | Louis Feuillade (1873-1925) | Public domain |
| `series-2-s1e4-still` | [Les Vampires - Le spectre.jpg](https://commons.wikimedia.org/wiki/File:Les_Vampires_-_Le_spectre.jpg) | Louis Feuillade, George Meirs | Public domain |
| `series-2-s1e6-still` | [Les Vampires - Les yeux qui fascinent.jpg](https://commons.wikimedia.org/wiki/File:Les_Vampires_-_Les_yeux_qui_fascinent.jpg) | Louis Feuillade, George Meirs | Public domain |
| `series-2-s1e7-still` | [Les Vampires - Satanas.jpg](https://commons.wikimedia.org/wiki/File:Les_Vampires_-_Satanas.jpg) | Louis Feuillade, George Meirs | Public domain |
| `series-2-s1e8-still` | [Les Vampires - Le Maître de la foudre - Irma Vep au Chat-Huant.jpg](https://commons.wikimedia.org/wiki/File:Les_Vampires_-_Le_Ma%C3%AEtre_de_la_foudre_-_Irma_Vep_au_Chat-Huant.jpg) | Louis Feuillade | Public domain |
| `series-2-s1e9-still` | [Les Vampires - L'Homme des poisons - Irma Vep en danger.jpg](https://commons.wikimedia.org/wiki/File:Les_Vampires_-_L%27Homme_des_poisons_-_Irma_Vep_en_danger.jpg) | Louis Feuillade (1873-1925) | Public domain |
| `series-2-s1e10-still` | [Les Vampires - Les noces sanglantes.jpg](https://commons.wikimedia.org/wiki/File:Les_Vampires_-_Les_noces_sanglantes.jpg) | Louis Feuillade, George Meirs | Public domain |
| `series-3-poster` | [Fantômas - Louis Feuillade (1913).jpg](https://commons.wikimedia.org/wiki/File:Fant%C3%B4mas_-_Louis_Feuillade_(1913).jpg) | Anonymous | Public domain |
| `series-3-backdrop` | [Fantômas - Juve contre Fantômas.jpg](https://commons.wikimedia.org/wiki/File:Fant%C3%B4mas_-_Juve_contre_Fant%C3%B4mas.jpg) | Louis Feuillade | Public domain |
| `series-3-s1e2-still` | [Fantômas - Juve contre Fantômas - Feuillade.jpg](https://commons.wikimedia.org/wiki/File:Fant%C3%B4mas_-_Juve_contre_Fant%C3%B4mas_-_Feuillade.jpg) | Anonymous | Public domain |
| `series-3-s1e3-still` | [Fantômas - Le mort qui tue.jpg](https://commons.wikimedia.org/wiki/File:Fant%C3%B4mas_-_Le_mort_qui_tue.jpg) | Anonymous | Public domain |
| `musidora-portrait` | [Les Vampires - Irma Vep (Mlle Musidora).jpg](https://commons.wikimedia.org/wiki/File:Les_Vampires_-_Irma_Vep_(Mlle_Musidora).jpg) | Unknown | Public domain |
| `movie-10-poster` | [Film Nosferatu (van F, SFA008003709.jpg](https://commons.wikimedia.org/wiki/File:Film_Nosferatu_(van_F,_SFA008003709.jpg) | Unknown | Public domain |
| `movie-10-backdrop` | [Nosferatu (1922) - Count Orlok Standing In A Wooden Doorway.png](https://commons.wikimedia.org/wiki/File:Nosferatu_(1922)_-_Count_Orlok_Standing_In_A_Wooden_Doorway.png) | F. W. Murnau / Henrik Galeen | Public domain |
| `movie-11-poster` | [Phantom of the opera 1925 poster.jpg](https://commons.wikimedia.org/wiki/File:Phantom_of_the_opera_1925_poster.jpg) | Universal Pictures | Public domain |
| `movie-11-backdrop`, `chaney-portrait` | [Lon Chaney as The Phantom.jpg](https://commons.wikimedia.org/wiki/File:Lon_Chaney_as_The_Phantom.jpg) | Universal Pictures | Public domain |
| `movie-12-poster` | [The Cabinet of Doctor Caligari Movie poster.jpg](https://commons.wikimedia.org/wiki/File:The_Cabinet_of_Doctor_Caligari_Movie_poster.jpg) | Lionel S. Reiss | Public domain |
| `movie-12-backdrop` | [1919 Erich Ludwig Stahl und Otto Arpke Lithographie Filmplakat Das Cabinet des Dr. Caligari, DECLA Film Gesellschaft, Berlin.jpg](https://commons.wikimedia.org/wiki/File:1919_Erich_Ludwig_Stahl_und_Otto_Arpke_Lithographie_Filmplakat_Das_Cabinet_des_Dr._Caligari,_DECLA_Film_Gesellschaft,_Berlin.jpg) | Erich Ludwig Stahl / Otto Arpke | Public domain |
| `movie-13-poster`, `movie-13-backdrop` | [Chaplin The Kid.jpg](https://commons.wikimedia.org/wiki/File:Chaplin_The_Kid.jpg) | First National | Public domain |
| `schreck-portrait` | [Max Schreck as Count Orlok in Nosferatu – Eine Symphonie des Grauens (1922).jpg](https://commons.wikimedia.org/wiki/File:Max_Schreck_as_Count_Orlok_in_Nosferatu_%E2%80%93_Eine_Symphonie_des_Grauens_(1922).jpg) | F. W. Murnau | Public domain |
