$(document).ready(async function() {
    var pageFragments = [
        'home.html',
        'my-tracks.html',
        'artist.html',
        'search.html',
        'catalog.html',
        'archived-songs.html',
        'archived-refills.html',
        'links.html',
        'tutorials.html',
        'tutorials/tutorial-oscillators.html',
        'tutorials/tutorial-kick-drum.html',
        'tutorials/tutorial-hi-hat.html',
        'tutorials/tutorial-open-hi-hat.html',
        'tutorials/tutorial-snare-drum.html',
        'tutorials/tutorial-bass.html',
        'tutorials/tutorial-pwm-lead.html',
        'tutorials/tutorial-fm-synthesis.html',
        'tutorials/tutorial-fm-bell.html',
        'tutorials/tutorial-super-saw.html',
        'about.html'
    ];

    try {
        var pages = await Promise.all(pageFragments.map(function(filename) {
            return fetch('/pages/' + filename).then(function(response) {
                if (!response.ok) {
                    throw new Error('Unable to load page: ' + filename);
                }
                return response.text();
            });
        }));
        $('#site-content').html(pages.join('\n'));
    } catch (error) {
        $('#site-content')
            .empty()
            .append($('<p>').addClass('form-message error').text(error.message));
        return;
    }

    var defaultMetadata = {
        title: 'Reason Station | Share Reason Music & Sound Synthesis',
        description: 'Discover, share, and download Reason music projects while learning sound synthesis techniques from other artists.'
    };

    function getPageId(url) {
        return url.searchParams.get('tutorial') === 'the-oscillators'
            ? 'tutorial-oscillators-page'
            : url.searchParams.get('tutorial') === 'simple-fm-bell-using-subtractor'
            ? 'tutorial-fm-bell-page'
            : url.searchParams.get('tutorial') === 'fm-synthesis-using-subtractor'
            ? 'tutorial-fm-synthesis-page'
            : url.searchParams.get('tutorial') === 'creating-a-basic-super-saw'
            ? 'tutorial-super-saw-page'
            : url.searchParams.get('tutorial') === 'creating-a-pwm-lead'
            ? 'tutorial-pwm-lead-page'
            : url.searchParams.get('tutorial') === 'creating-a-bass'
            ? 'tutorial-bass-page'
            : url.searchParams.get('tutorial') === 'creating-a-snare-drum'
            ? 'tutorial-snare-page'
            : url.searchParams.get('tutorial') === 'creating-an-open-hi-hat'
            ? 'tutorial-open-hi-hat-page'
            : url.searchParams.get('tutorial') === 'creating-a-hi-hat'
            ? 'tutorial-hi-hat-page'
            : url.searchParams.get('tutorial') === 'creating-a-kick-drum'
            ? 'tutorial-detail-page'
            : url.searchParams.get('view') === 'tutorials'
            ? 'tutorials-page'
            : url.searchParams.get('view') === 'about'
            ? 'about-page'
            : url.searchParams.get('view') === 'links'
            ? 'links-page'
            : url.searchParams.get('view') === 'my-tracks'
            ? 'my-tracks-page'
            : url.searchParams.get('view') === 'artists'
            ? 'artists-page'
            : url.searchParams.get('view') === 'tracks'
            ? 'tracks-catalog-page'
            : url.searchParams.get('view') === 'patches'
            ? 'patches-page'
            : url.searchParams.get('view') === 'archived-songs'
            ? 'archived-songs-page'
            : url.searchParams.get('view') === 'archived-refills'
            ? 'archived-refills-page'
            : url.searchParams.has('artistAlias') ? 'artist-page'
            : url.searchParams.has('search') ? 'search-page' : 'home-page';
    }

    function setMetaContent(selector, content) {
        $(selector).attr('content', content);
    }

    function updatePageMetadata(pageId, url) {
        var artistAlias = (url.searchParams.get('artistAlias') || '').trim();
        var pageMetadata = {
            'home-page': defaultMetadata,
            'artist-page': {
                title: (artistAlias || 'Artist') + ' | Reason Station',
                description: artistAlias
                    ? 'Explore Reason music projects, tracks, and patches shared by ' + artistAlias + ' on Reason Station.'
                    : 'Explore artist tracks, patches, and Reason music projects shared on Reason Station.'
            },
            'links-page': {
                title: 'Reason Resources & Tutorials | Reason Station',
                description: 'Explore selected Reason Studios resources, sound synthesis guides, and music production tutorials.'
            },
            'tutorials-page': {
                title: 'Beginner Synthesis Tutorials | Reason Station',
                description: 'Learn synthesis from the ground up with beginner tutorials using Reason Subtractor and effects.'
            },
            'tutorial-oscillators-page': {
                title: 'The Oscillators | Reason Station',
                description: 'Learn how sine, square, triangle, and sawtooth oscillators are built from fundamental frequencies and harmonics.'
            },
            'tutorial-detail-page': {
                title: 'Creating a Kick Drum with Subtractor | Reason Station',
                description: 'Learn how to create a kick drum using Reason Subtractor.'
            },
            'tutorial-hi-hat-page': {
                title: 'Creating a Hi-Hat with Subtractor | Reason Station',
                description: 'Learn how to create a hi-hat using the Noise Generator and high-pass filter in Reason Subtractor.'
            },
            'tutorial-open-hi-hat-page': {
                title: 'Creating an Open Hi-Hat with Subtractor | Reason Station',
                description: 'Learn how to create an open hi-hat with a longer noise decay and distortion in Reason Subtractor.'
            },
            'tutorial-snare-page': {
                title: 'Creating a Snare Drum with Subtractor | Reason Station',
                description: 'Learn how to create a snare drum using two Reason Subtractors, a Line Mixer, compression, and distortion.'
            },
            'tutorial-bass-page': {
                title: 'Creating a Bass with Subtractor | Reason Station',
                description: 'Learn how to create a bass sound using sawtooth oscillators, a low-pass filter, and sidechain compression in Reason Subtractor.'
            },
            'tutorial-pwm-lead-page': {
                title: 'Creating a PWM Lead or Pad with Subtractor | Reason Station',
                description: 'Learn how to create a rich lead or pad using pulse width modulation, effects, and a chord progression in Reason Subtractor.'
            },
            'tutorial-fm-synthesis-page': {
                title: 'FM Synthesis Using Subtractor | Reason Station',
                description: 'Learn basic FM synthesis by routing envelope and sine-wave CV signals to oscillator pitch in Reason Subtractor.'
            },
            'tutorial-fm-bell-page': {
                title: 'A Nice Simple FM Bell Sound Using Subtractor | Reason Station',
                description: 'Learn how to create a simple FM bell sound with two sine-wave oscillators and Subtractor\'s FM control.'
            },
            'tutorial-super-saw-page': {
                title: 'Creating a Basic Super Saw with Subtractor | Reason Station',
                description: 'Learn how to layer and detune eight sawtooth oscillators with four Reason Subtractors to create a rich super saw sound.'
            },
            'about-page': {
                title: 'About Reason Station',
                description: 'Learn why Reason Station was created as a community for sharing Reason projects and sound synthesis techniques.'
            },
            'search-page': {
                title: 'Search Tracks | Reason Station',
                description: 'Search for artists and Reason music projects shared by the Reason Station community.'
            },
            'my-tracks-page': {
                title: 'My Tracks | Reason Station',
                description: 'Manage your Reason Station tracks and project uploads.'
            },
            'artists-page': {
                title: 'Artists | Reason Station',
                description: 'Browse artists sharing Reason music projects on Reason Station.'
            },
            'tracks-catalog-page': {
                title: 'Tracks | Reason Station',
                description: 'Browse Reason music projects shared by the Reason Station community.'
            },
            'patches-page': {
                title: 'Patches | Reason Station',
                description: 'Browse Reason instrument and effect patches shared by the community.'
            },
            'archived-songs-page': {
                title: 'Archived Songs | Reason Station',
                description: 'Browse the archive of classic Reason Station songs and music projects.'
            },
            'archived-refills-page': {
                title: 'Archived Refills | Reason Station',
                description: 'Browse the archive of classic Reason Station ReFills.'
            }
        }[pageId] || defaultMetadata;
        var shouldIndex = pageId !== 'search-page' && pageId !== 'my-tracks-page';
        var canonicalUrl = new URL('/', window.location.origin);

        if (pageId === 'artist-page' && artistAlias) {
            canonicalUrl.searchParams.set('artistAlias', artistAlias);
        } else if (pageId === 'tutorial-oscillators-page') {
            canonicalUrl.searchParams.set('tutorial', 'the-oscillators');
        } else if (pageId === 'tutorial-fm-bell-page') {
            canonicalUrl.searchParams.set('tutorial', 'simple-fm-bell-using-subtractor');
        } else if (pageId === 'tutorial-fm-synthesis-page') {
            canonicalUrl.searchParams.set('tutorial', 'fm-synthesis-using-subtractor');
        } else if (pageId === 'tutorial-super-saw-page') {
            canonicalUrl.searchParams.set('tutorial', 'creating-a-basic-super-saw');
        } else if (pageId === 'tutorial-pwm-lead-page') {
            canonicalUrl.searchParams.set('tutorial', 'creating-a-pwm-lead');
        } else if (pageId === 'tutorial-bass-page') {
            canonicalUrl.searchParams.set('tutorial', 'creating-a-bass');
        } else if (pageId === 'tutorial-snare-page') {
            canonicalUrl.searchParams.set('tutorial', 'creating-a-snare-drum');
        } else if (pageId === 'tutorial-open-hi-hat-page') {
            canonicalUrl.searchParams.set('tutorial', 'creating-an-open-hi-hat');
        } else if (pageId === 'tutorial-hi-hat-page') {
            canonicalUrl.searchParams.set('tutorial', 'creating-a-hi-hat');
        } else if (pageId === 'tutorial-detail-page') {
            canonicalUrl.searchParams.set('tutorial', 'creating-a-kick-drum');
        } else if (pageId === 'tutorials-page') {
            canonicalUrl.searchParams.set('view', 'tutorials');
        } else if (pageId === 'links-page') {
            canonicalUrl.searchParams.set('view', 'links');
        } else if (pageId === 'about-page') {
            canonicalUrl.searchParams.set('view', 'about');
        } else if (pageId === 'artists-page') {
            canonicalUrl.searchParams.set('view', 'artists');
        } else if (pageId === 'tracks-catalog-page') {
            canonicalUrl.searchParams.set('view', 'tracks');
        } else if (pageId === 'patches-page') {
            canonicalUrl.searchParams.set('view', 'patches');
        } else if (pageId === 'archived-songs-page') {
            canonicalUrl.searchParams.set('view', 'archived-songs');
        } else if (pageId === 'archived-refills-page') {
            canonicalUrl.searchParams.set('view', 'archived-refills');
        }

        document.title = pageMetadata.title;
        $('link[rel="canonical"]').attr('href', canonicalUrl.href);
        setMetaContent('meta[name="description"]', pageMetadata.description);
        setMetaContent('meta[name="robots"]', shouldIndex
            ? 'index, follow, max-image-preview:large, max-snippet:-1, max-video-preview:-1'
            : 'noindex, follow');
        setMetaContent('meta[property="og:title"]', pageMetadata.title);
        setMetaContent('meta[property="og:description"]', pageMetadata.description);
        setMetaContent('meta[property="og:url"]', canonicalUrl.href);
        setMetaContent('meta[property="og:image"]',
            new URL('/images/logo_by_chatgpt.jpg', window.location.origin).href);
        setMetaContent('meta[name="twitter:title"]', pageMetadata.title);
        setMetaContent('meta[name="twitter:description"]', pageMetadata.description);
        setMetaContent('meta[name="twitter:image"]',
            new URL('/images/logo_by_chatgpt.jpg', window.location.origin).href);
    }

    function addWebsiteStructuredData() {
        $('#website-structured-data').text(JSON.stringify({
            '@context': 'https://schema.org',
            '@type': 'WebSite',
            name: 'Reason Station',
            url: new URL('/', window.location.origin).href,
            description: defaultMetadata.description,
            potentialAction: {
                '@type': 'SearchAction',
                target: {
                    '@type': 'EntryPoint',
                    urlTemplate: new URL('/?search={search_term_string}', window.location.origin).href
                },
                'query-input': 'required name=search_term_string'
            }
        }));
    }

    window.showPage = function(targetUrl, updateHistory) {
        window.closeContextMenu(false);
        var url = targetUrl instanceof URL ? targetUrl : new URL(targetUrl, window.location.origin);
        var pageId = getPageId(url);
        if (updateHistory) {
            window.history.pushState({}, '', url.pathname + url.search + url.hash);
        }

        $('#home-page, #my-tracks-page, #artist-page, #search-page, #links-page, #tutorials-page, #tutorial-oscillators-page, #tutorial-detail-page, #tutorial-hi-hat-page, #tutorial-open-hi-hat-page, #tutorial-snare-page, #tutorial-bass-page, #tutorial-pwm-lead-page, #tutorial-fm-synthesis-page, #tutorial-fm-bell-page, #tutorial-super-saw-page, #about-page, #artists-page, #tracks-catalog-page, #patches-page, #archived-songs-page, #archived-refills-page').attr('hidden', true);
        $('#' + pageId).removeAttr('hidden');
        $('.catalog-nav a').removeAttr('aria-current')
            .filter(function() {
                return new URL(this.href).searchParams.get('view') === url.searchParams.get('view');
            }).attr('aria-current', 'page');
        window.updateSearchButtonState();
        updatePageMetadata(pageId, url);

        if (pageId === 'home-page' && window.loadDiscovery) {
            window.loadDiscovery();
        } else if (pageId === 'artist-page' && window.initializeArtistPage) {
            window.initializeArtistPage();
        } else if (pageId === 'my-tracks-page' && window.initializeMyTracks) {
            window.initializeMyTracks();
        } else if (pageId === 'search-page') {
            window.loadSearchPage(url);
        } else if (pageId === 'artists-page') {
            window.loadCatalogPage('artists', url);
        } else if (pageId === 'tracks-catalog-page') {
            window.loadCatalogPage('tracks', url);
        } else if (pageId === 'patches-page') {
            window.loadCatalogPage('patches', url);
        } else if (pageId === 'archived-songs-page') {
            window.loadCatalogPage('archived-songs', url);
        } else if (pageId === 'archived-refills-page') {
            window.loadCatalogPage('archived-refills', url);
        }
    };

    function navigateInternalLink(event) {
        if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey || event.button !== 0) {
            return;
        }
        event.preventDefault();
        window.showPage(this.href, true);
        if (this.matches('.tutorial-card')) {
            window.scrollTo(0, 0);
        }
    }

    $(document).on('click', '.logo-title, .artist-discovery-item a, .sidebar-artist-item a, .catalog-table a:not(.catalog-download-link):not(.track-detail-link):not(.patch-detail-link), .tutorial-card, .tutorial-back-link',
        navigateInternalLink);
    $('#my-tracks-link, #tutorials-link, #links-link, #about-link, #artists-link, #tracks-link, #patches-link, #archived-songs-link, #archived-refills-link')
        .on('click', navigateInternalLink);

    function openHeaderContextMenu(event) {
        var tutorials = this.id === 'tutorials-link';
        var items = $(tutorials ? '#tutorials-page .tutorial-card' : '#links-page .featured-link')
            .map(function() {
                var link = document.createElement('a');
                link.href = this.href;
                var title = this.querySelector('strong') || this.querySelector('img');
                link.textContent = title.tagName === 'IMG' ? title.alt.replace(/^Visit /, '') : title.textContent;
                if (tutorials) {
                    link.addEventListener('click', function(event) {
                        navigateInternalLink.call(this, event);
                        if (event.defaultPrevented) {
                            window.scrollTo(0, 0);
                        }
                    });
                } else {
                    link.target = this.target;
                    link.rel = this.rel;
                }
                return link;
            }).get();
        window.showContextMenu(event, this, tutorials ? 'Tutorials' : 'Links', items);
    }

    $('#tutorials-link, #links-link')
        .attr({'aria-haspopup': 'menu', 'aria-expanded': 'false'})
        .on('contextmenu', openHeaderContextMenu)
        .on('keydown', function(event) {
            if (event.key === 'ContextMenu' || (event.shiftKey && event.key === 'F10')) {
                openHeaderContextMenu.call(this, event);
            }
        });
    window.addEventListener('popstate', function() {
        window.showPage(window.location.href, false);
    });

    function openAuthDialog(dialogId) {
        var dialog = document.getElementById(dialogId);
        if (dialog && typeof dialog.showModal === 'function') {
            if (document.querySelector('.auth-dialog[open]')) {
                document.querySelector('.auth-dialog[open]').close();
            }
            dialog.showModal();
            var firstInput = dialog.querySelector('input');
            if (firstInput) {
                firstInput.focus();
            }
        }
    }

    $('[data-auth-dialog]').on('click', function(event) {
        var dialogId = $(this).attr('data-auth-dialog');
        if (dialogId) {
            event.preventDefault();
            openAuthDialog(dialogId);
        }
    });

    $('[data-dialog-close]').on('click', function() {
        $(this).closest('dialog')[0].close();
    });

    $('.auth-dialog').on('mousedown', function(event) {
        if (event.target === this) {
            this.close();
        }
    });

    var authQuery = new URL(window.location.href).searchParams;
    if (authQuery.get('login') === 'true' || authQuery.has('error')) {
        openAuthDialog('login-dialog');
    } else if (authQuery.get('register') === 'true') {
        openAuthDialog('register-dialog');
    }

    var currentUrl = new URL(window.location.href);
    window.initializeSearchPage();
    window.initializeTutorialsPage();
    window.initializeCatalogPages();
    addWebsiteStructuredData();
    window.showPage(currentUrl, false);

    window.fetchCurrentUser()
        .then(function(response) {
            if (!response.ok) {
                throw new Error('not authenticated');
            }
            return response.json();
        })
        .then(function(user) {
            $('#auth-link').text('Logout')
                .attr('href', '/logout')
                .removeAttr('data-auth-dialog');
            $('#login-link').hide();
            $('#my-tracks-link').removeAttr('hidden');
            $('#auth-status').text('Signed in as ' + user.username);
        })
        .catch(function(error) {
            var authStatus = $('#auth-status');
            if (authStatus.length) {
                authStatus.text(error.message === 'not authenticated'
                    ? 'Sign in to use the protected API.'
                    : error.message);
            }
        });
});
