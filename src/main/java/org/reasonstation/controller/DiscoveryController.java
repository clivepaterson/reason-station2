package org.reasonstation.controller;

import org.reasonstation.repository.PatchRepository;
import org.reasonstation.repository.TrackRepository;
import org.reasonstation.service.S3StorageService;
import org.reasonstation.service.DiscoveryFeedService;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.bind.annotation.RequestParam;

import java.util.Map;

@RestController
@RequestMapping("/api/discovery")
public class DiscoveryController {
    private static final int SEARCH_PAGE_SIZE = 20;
    private static final int ARTIST_PAGE_SIZE = 20;
    private static final int MAX_ARTIST_ALIAS_LENGTH = 255;
    private static final int MAX_SEARCH_TERM_LENGTH = 100;

    private final TrackRepository tracks;
    private final PatchRepository patches;
    private final S3StorageService storage;
    private final DiscoveryFeedService feeds;

    public DiscoveryController(TrackRepository tracks, PatchRepository patches, S3StorageService storage,
                               DiscoveryFeedService feeds) {
        this.tracks = tracks;
        this.patches = patches;
        this.storage = storage;
        this.feeds = feeds;
    }

    @GetMapping("/artists")
    public Object randomArtists() {
        return tracks.findRandomArtistAliases(3).stream()
                .map(alias -> Map.of("artistAlias", alias))
                .toList();
    }

    @GetMapping("/artists-with-track-count")
    public Object randomArtistsWithTrackCount() {
        return feeds.findRandomArtistAliasesWithTrackCount(3).stream()
                .map(artist -> Map.of(
                        "artistAlias", artist.artistAlias(),
                        "trackCount", artist.trackCount(),
                        "dateCreated", artist.dateCreated()))
                .toList();
    }

    @GetMapping("/tracks")
    public Object randomTracks() {
        return feeds.findRandomTracks(10).stream()
                .map(track -> new TrackDiscoveryResponse(
                        track.trackid(),
                        track.artistAlias(),
                        track.trackName(),
                        track.musicStyle(),
                        track.filename(),
                        track.filesize(),
                        track.downloadCount(),
                        track.averageTrackRating(),
                        track.dateUploaded(), track.audioLink(), track.programVersion(), track.imageUri(),
                        track.audioUri(), track.audioFilesize(), imageUrl(track.imageUri()), track.vstsUsed()))
                .toList();
    }

    @GetMapping("/tracks/{trackid}")
    public ResponseEntity<?> track(@PathVariable Long trackid) {
        if (trackid < 1) {
            return ResponseEntity.badRequest().body(Map.of("error", "Track ID must be a positive integer."));
        }
        return tracks.findWithRatingById(trackid)
                .map(track -> ResponseEntity.ok(new TrackDiscoveryResponse(
                        track.trackid(), track.artistAlias(), track.trackName(), track.musicStyle(),
                        track.filename(), track.filesize(), track.downloadCount(), track.averageTrackRating(),
                        track.dateUploaded(), track.audioLink(), track.programVersion(), track.imageUri(),
                        track.audioUri(), track.audioFilesize(), imageUrl(track.imageUri()), track.vstsUsed())))
                .orElseGet(() -> ResponseEntity.notFound().build());
    }

    @GetMapping("/patches/{patchid}")
    public ResponseEntity<?> patch(@PathVariable Long patchid) {
        if (patchid < 1) {
            return ResponseEntity.badRequest().body(Map.of("error", "Patch ID must be a positive integer."));
        }
        return patches.findWithRatingById(patchid)
                .map(patch -> ResponseEntity.ok(PatchCardResponse.from(patch, imageUrl(patch.patchImgUri()))))
                .orElseGet(() -> ResponseEntity.notFound().build());
    }

    @GetMapping("/popular-tracks")
    public Object popularTracksThisWeek() {
        return feeds.findMostDownloadedTracksThisWeek(5);
    }

    @GetMapping("/highest-rated-tracks")
    public Object highestRatedTracksThisWeek() {
        return feeds.findHighestRatedTracksThisWeek(3);
    }

    @GetMapping("/popular-artists")
    public Object popularArtistsThisMonth() {
        return feeds.findMostDownloadedArtistsThisMonth(3).stream()
                .map(artist -> Map.of(
                        "artistAlias", artist.artistAlias(),
                        "downloadCount", artist.downloadCount()))
                .toList();
    }

    @GetMapping("/highest-rated-patches")
    public Object highestRatedPatches() {
        return feeds.findHighestRatedPatches(10);
    }

    @GetMapping("/newest-tracks")
    public Object newestTracks() {
        return feeds.findNewestTracks(10).stream()
                .map(track -> new NewestTrackResponse(
                        track.getTrackid(), track.getArtistAlias(), track.getTrackName(),
                        track.getMusicStyle(), track.getFilename(), track.getDateUploaded(),
                        track.getAudioUri(), track.getImageUri()))
                .toList();
    }

    private record NewestTrackResponse(
            Long trackid, String artistAlias, String trackName, String musicStyle,
            String filename, java.time.Instant dateUploaded, String audioUri, String imageUri) {
    }

    @GetMapping("/artist-tracks")
    public ResponseEntity<?> artistTracks(
            @RequestParam("artistAlias") String artistAlias,
            @RequestParam(value = "page", defaultValue = "1") int page) {
        String normalizedAlias = normalizeArtistAlias(artistAlias);
        if (normalizedAlias == null) {
            return invalidArtistAlias();
        }
        if (page < 1) {
            return invalidPage();
        }
        long totalElements = tracks.countByArtistAlias(normalizedAlias);
        long offset = (long) (page - 1) * ARTIST_PAGE_SIZE;
        var results = tracks.findByArtistAlias(normalizedAlias, ARTIST_PAGE_SIZE, offset).stream()
                .map(track -> new TrackDiscoveryResponse(
                        track.trackid(),
                        track.artistAlias(),
                        track.trackName(),
                        track.musicStyle(),
                        track.filename(),
                        track.filesize(),
                        track.downloadCount(),
                        track.averageTrackRating(),
                        track.dateUploaded(), track.audioLink(), track.programVersion(), track.imageUri(),
                        track.audioUri(), track.audioFilesize(), imageUrl(track.imageUri()), track.vstsUsed()))
                .toList();
        return ResponseEntity.ok(new TrackSearchPageResponse(
                results, page, ARTIST_PAGE_SIZE, totalElements,
                (int) ((totalElements + ARTIST_PAGE_SIZE - 1) / ARTIST_PAGE_SIZE)));
    }

    @GetMapping("/artist-patches")
    public ResponseEntity<?> artistPatches(
            @RequestParam("artistAlias") String artistAlias,
            @RequestParam(value = "page", defaultValue = "1") int page) {
        String normalizedAlias = normalizeArtistAlias(artistAlias);
        if (normalizedAlias == null) {
            return invalidArtistAlias();
        }
        if (page < 1) {
            return invalidPage();
        }
        long totalElements = patches.countByArtistAlias(normalizedAlias);
        long offset = (long) (page - 1) * ARTIST_PAGE_SIZE;
        var results = patches.findWithRatingsByArtistAlias(normalizedAlias, ARTIST_PAGE_SIZE, offset).stream()
                .map(patch -> PatchCardResponse.from(patch, imageUrl(patch.patchImgUri())))
                .toList();
        return ResponseEntity.ok(new PatchPageResponse(
                results, page, ARTIST_PAGE_SIZE, totalElements,
                (int) ((totalElements + ARTIST_PAGE_SIZE - 1) / ARTIST_PAGE_SIZE)));
    }

    @GetMapping("/search")
    public ResponseEntity<?> searchTracks(
            @RequestParam("query") String query,
            @RequestParam(value = "page", defaultValue = "1") int page) {
        if (query == null) {
            return ResponseEntity.badRequest()
                    .body(Map.of("error", "A search term is required."));
        }
        String searchTerm = query.trim();
        long alphanumericCharacterCount = searchTerm.codePoints()
                .filter(Character::isLetterOrDigit)
                .limit(3)
                .count();
        if (alphanumericCharacterCount < 3) {
            return ResponseEntity.badRequest()
                    .body(Map.of("error", "Search terms must contain at least 3 alphanumeric characters."));
        }
        if (searchTerm.length() > MAX_SEARCH_TERM_LENGTH) {
            return ResponseEntity.badRequest()
                    .body(Map.of("error", "Search terms must be 100 characters or fewer."));
        }
        if (page < 1) {
            return ResponseEntity.badRequest()
                    .body(Map.of("error", "Page numbers must be 1 or greater."));
        }

        long totalElements = tracks.countByArtistAliasOrTrackName(searchTerm);
        int totalPages = (int) ((totalElements + SEARCH_PAGE_SIZE - 1) / SEARCH_PAGE_SIZE);
        long offset = (long) (page - 1) * SEARCH_PAGE_SIZE;
        var results = tracks.searchByArtistAliasOrTrackName(searchTerm, SEARCH_PAGE_SIZE, offset).stream()
                .map(track -> new TrackDiscoveryResponse(
                        track.trackid(),
                        track.artistAlias(),
                        track.trackName(),
                        track.musicStyle(),
                        track.filename(),
                        track.filesize(),
                        track.downloadCount(),
                        track.averageTrackRating(),
                        track.dateUploaded(), track.audioLink(), track.programVersion(), track.imageUri(),
                        track.audioUri(), track.audioFilesize(), imageUrl(track.imageUri()), track.vstsUsed()))
                .toList();

        return ResponseEntity.ok(new TrackSearchPageResponse(
                results,
                page,
                SEARCH_PAGE_SIZE,
                totalElements,
                totalPages));
    }

    private java.net.URI imageUrl(String imageUri) {
        return imageUri == null || imageUri.isBlank() ? null : storage.createImageUrl(imageUri);
    }

    private String normalizeArtistAlias(String artistAlias) {
        if (artistAlias == null) {
            return null;
        }
        String normalizedAlias = artistAlias.trim();
        return normalizedAlias.isEmpty() || normalizedAlias.length() > MAX_ARTIST_ALIAS_LENGTH
                ? null
                : normalizedAlias;
    }

    private ResponseEntity<Map<String, String>> invalidArtistAlias() {
        return ResponseEntity.badRequest()
                .body(Map.of("error", "Artist alias must be 1-255 characters."));
    }

    private ResponseEntity<Map<String, String>> invalidPage() {
        return ResponseEntity.badRequest()
                .body(Map.of("error", "Page numbers must be 1 or greater."));
    }

    private record PatchPageResponse(
            java.util.List<PatchCardResponse> results,
            int page,
            int pageSize,
            long totalElements,
            int totalPages) {
    }

    private record TrackSearchPageResponse(
            java.util.List<TrackDiscoveryResponse> results,
            int page,
            int pageSize,
            long totalElements,
            int totalPages) {
    }

    private record TrackDiscoveryResponse(
            Long trackid,
            String artistAlias,
            String trackName,
            String musicStyle,
            String filename,
            Long filesize,
            long downloadCount,
            Double averageTrackRating,
            java.time.Instant dateUploaded,
            String audioLink,
            String programVersion,
            String imageUri,
            String audioUri,
            Long audioFilesize,
            java.net.URI imageUrl,
            String vstsUsed) {
    }

}
