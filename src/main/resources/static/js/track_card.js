(function() {
    var dialog;
    var dialogContent;
    var requestId = 0;
    var vstPopup;
    var vstTrigger;
    var vstHideTimer;

    function hideVstInfo() {
        clearTimeout(vstHideTimer);
        if (vstTrigger) {
            vstTrigger.removeAttribute('aria-describedby');
            vstTrigger = null;
        }
        if (vstPopup && vstPopup.matches(':popover-open')) {
            vstPopup.hidePopover();
        }
    }

    function scheduleHideVstInfo() {
        clearTimeout(vstHideTimer);
        vstHideTimer = setTimeout(function() {
            if (vstTrigger && (vstTrigger.matches(':hover') || document.activeElement === vstTrigger
                    || vstPopup.matches(':hover'))) {
                return;
            }
            hideVstInfo();
        }, 150);
    }

    function showVstInfo(trigger, text) {
        hideVstInfo();
        if (!vstPopup) {
            vstPopup = document.createElement('div');
            vstPopup.id = 'vst-info-popup';
            vstPopup.className = 'vst-info-popup';
            vstPopup.setAttribute('popover', 'manual');
            vstPopup.setAttribute('role', 'tooltip');
            appendTextElement(vstPopup, 'h2', '', 'VSTs Used');
            appendTextElement(vstPopup, 'div', 'vst-info-text', '');
            vstPopup.addEventListener('mouseenter', function() { clearTimeout(vstHideTimer); });
            vstPopup.addEventListener('mouseleave', scheduleHideVstInfo);
            document.addEventListener('keydown', function(event) {
                if (event.key === 'Escape' && vstTrigger) {
                    event.preventDefault();
                    event.stopPropagation();
                    hideVstInfo();
                }
            }, true);
            document.addEventListener('pointerdown', function(event) {
                if (vstTrigger && !vstTrigger.contains(event.target) && !vstPopup.contains(event.target)) {
                    hideVstInfo();
                }
            });
            document.addEventListener('scroll', function(event) {
                if (!vstPopup.contains(event.target)) {
                    hideVstInfo();
                }
            }, true);
            document.addEventListener('close', function(event) {
                if (vstTrigger && event.target.contains(vstTrigger)) {
                    hideVstInfo();
                }
            }, true);
            window.addEventListener('resize', hideVstInfo);
        }
        // The top layer keeps notes visible outside scrolling tables and modal track cards.
        (trigger.closest('dialog') || document.body).appendChild(vstPopup);
        vstPopup.querySelector('.vst-info-text').textContent = text.replace(/\r\n?/g, '\n');
        vstTrigger = trigger;
        trigger.setAttribute('aria-describedby', vstPopup.id);
        vstPopup.showPopover();
        var bounds = trigger.getBoundingClientRect();
        var left = Math.max(16, Math.min(bounds.left, window.innerWidth - vstPopup.offsetWidth - 16));
        var top = bounds.bottom + 8;
        if (top + vstPopup.offsetHeight > window.innerHeight - 16) {
            top = Math.max(16, bounds.top - vstPopup.offsetHeight - 8);
        }
        vstPopup.style.left = left + 'px';
        vstPopup.style.top = top + 'px';
    }

    function ensureCardDialog() {
        if (dialog) {
            return;
        }
        dialog = document.createElement('dialog');
        dialog.className = 'track-card-dialog';
        dialog.setAttribute('aria-label', 'Track details');
        var close = document.createElement('button');
        close.type = 'button';
        close.className = 'dialog-close';
        close.setAttribute('aria-label', 'Close track details');
        close.textContent = '\u00d7';
        close.addEventListener('click', function() { dialog.close(); });
        dialogContent = document.createElement('div');
        dialogContent.setAttribute('aria-live', 'polite');
        dialog.append(close, dialogContent);
        document.body.appendChild(dialog);
        dialog.addEventListener('mousedown', function(event) {
            if (event.target === dialog) {
                var bounds = dialog.getBoundingClientRect();
                if (event.clientX < bounds.left || event.clientX > bounds.right
                        || event.clientY < bounds.top || event.clientY > bounds.bottom) {
                    dialog.close();
                }
            }
        });
        dialog.addEventListener('close', function() {
            if (dialog.open) {
                return;
            }
            requestId++;
            dialogContent.replaceChildren();
        });
    }

    document.addEventListener('click', function(event) {
        if (event.defaultPrevented || event.button !== 0
                || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) {
            return;
        }
        var link = event.target.closest('a[href]');
        if (!link || link.hasAttribute('download') || (link.target && link.target !== '_self')) {
            return;
        }
        var url = new URL(link.href);
        var match = /^\/(tracks|patches)\/([1-9]\d*)\/?$/.exec(url.pathname);
        if (url.origin !== window.location.origin || !match) {
            return;
        }
        event.preventDefault();
        ensureCardDialog();
        var resource = match[1];
        var type = resource === 'patches' ? 'patch' : 'track';
        dialog.setAttribute('aria-label', resource === 'patches' ? 'Patch details' : 'Track details');
        dialog.querySelector('.dialog-close').setAttribute('aria-label', 'Close ' + type + ' details');
        var currentRequest = ++requestId;
        var status = document.createElement('p');
        status.className = 'form-message';
        status.textContent = 'Loading ' + type + '...';
        dialogContent.replaceChildren(status);
        dialogContent.setAttribute('aria-busy', 'true');
        if (!dialog.open) {
            dialog.showModal();
        }
        fetch('/api/discovery/' + resource + '/' + match[2])
            .then(function(response) {
                if (!response.ok) {
                    throw new Error(response.status === 404
                        ? 'This ' + type + ' could not be found.'
                        : 'Unable to load this ' + type + '. Please try again.');
                }
                return response.json();
            })
            .then(function(item) {
                if (currentRequest === requestId && dialog.open) {
                    dialogContent.replaceChildren(resource === 'patches'
                        ? window.createPatchCard(item) : window.createTrackCard(item, {showArtist: true}));
                }
            })
            .catch(function(error) {
                if (currentRequest === requestId && dialog.open) {
                    status.className = 'form-message error';
                    status.textContent = error.message;
                }
            })
            .finally(function() {
                if (currentRequest === requestId) {
                    dialogContent.setAttribute('aria-busy', 'false');
                }
            });
    });

    function appendTextElement(parent, tagName, className, text) {
        var element = document.createElement(tagName);
        element.className = className;
        element.textContent = text;
        parent.appendChild(element);
        return element;
    }

    window.formatFileSize = function(filesize) {
        if (typeof filesize !== 'number' || !Number.isFinite(filesize) || filesize < 0) {
            return null;
        }

        if (filesize < 1024) {
            return filesize.toLocaleString() + (filesize === 1 ? ' byte' : ' bytes');
        }

        if (filesize < 1024 * 1024) {
            return (Math.round(filesize / 1024 * 10) / 10).toLocaleString() + ' Kb';
        }

        return (Math.round(filesize / (1024 * 1024) * 10) / 10).toLocaleString() + ' Mb';
    };

    window.formatTrackFilename = function(track, fallback) {
        var filename = track.filename || fallback || 'Unnamed file';
        return filename + (track.programVersion ? ' (Reason ' + track.programVersion + ')' : '');
    };

    window.createDeleteCardButton = function(kind, id) {
        var button = document.createElement('button');
        button.className = 'delete-' + kind + '-button';
        button.type = 'button';
        button.dataset[kind + 'Id'] = id;
        button.setAttribute('aria-label', 'Delete ' + kind);
        button.title = 'Delete ' + kind;

        var icon = document.createElement('img');
        icon.src = '/images/trash-can.svg';
        icon.alt = '';
        button.appendChild(icon);
        return button;
    };

    window.createVstInfoIcon = function(vstsUsed, showLabel) {
        if (!vstsUsed || !vstsUsed.trim()) {
            return null;
        }
        var button = document.createElement('button');
        button.className = 'track-vst-info';
        button.type = 'button';
        var icon = appendTextElement(button, 'span', 'vst-info-icon', '');
        icon.setAttribute('aria-hidden', 'true');
        button.setAttribute('aria-label', 'VST Info');
        if (showLabel) {
            appendTextElement(button, 'span', 'vst-info-label', ' Info');
        }
        function show() { showVstInfo(button, vstsUsed); }
        button.addEventListener('mouseenter', show);
        button.addEventListener('focus', show);
        button.addEventListener('click', show);
        button.addEventListener('mouseleave', scheduleHideVstInfo);
        button.addEventListener('blur', scheduleHideVstInfo);
        return button;
    };

    window.addTrackVstInfo = function(filename, vstsUsed) {
        var vstInfo = window.createVstInfoIcon(vstsUsed, true);
        if (vstInfo) {
            var row = document.createElement('div');
            row.className = 'track-file-row';
            filename.replaceWith(row);
            row.append(filename, vstInfo);
        }
    };

    window.createTrackCard = function(track, options) {
        options = options || {};

        var item = document.createElement(options.tagName || 'article');
        item.className = ['track-card', options.className].filter(Boolean).join(' ');
        item.appendChild(window.createTrackArt(track));

        var downloadUrl = '/api/tracks/' + encodeURIComponent(track.trackid) + '/download';
        var downloadLabel = 'Download ' + track.trackName
            + (options.includeArtistInDownloadLabel === false ? '' : ' by ' + track.artistAlias);
        var content = document.createElement('div');
        content.className = 'track-card-content';
        item.appendChild(content);

        var heading = document.createElement('div');
        heading.className = 'track-card-heading';
        var title = document.createElement('h3');
        var titleLink = document.createElement('a');
        titleLink.href = '/tracks/' + encodeURIComponent(track.trackid);
        titleLink.textContent = track.trackName;
        title.appendChild(titleLink);
        heading.appendChild(title);
        appendTextElement(heading, 'span', 'track-style-badge', track.musicStyle);
        content.appendChild(heading);

        if (options.showArtist) {
            var artist = document.createElement('a');
            artist.className = 'track-artist-link';
            artist.href = '/index.html?artistAlias=' + encodeURIComponent(track.artistAlias);
            artist.textContent = 'by ' + track.artistAlias;
            content.appendChild(artist);
        }

        var filename = document.createElement('a');
        filename.className = 'track-file-meta';
        filename.href = downloadUrl;
        filename.setAttribute('aria-label', downloadLabel);
        filename.textContent = window.formatTrackFilename(track, options.filenameFallback);
        var formattedFilesize = window.formatFileSize(track.filesize);
        if (formattedFilesize) {
            appendTextElement(filename, 'span', 'track-link-filesize', ' (' + formattedFilesize + ')');
        }
        content.appendChild(filename);
        window.addTrackVstInfo(filename, track.vstsUsed);

        if (track.audioUri && track.audioUri.trim()) {
            var mp3Link = document.createElement('a');
            mp3Link.className = 'track-file-meta track-mp3-link';
            mp3Link.href = '/api/tracks/' + encodeURIComponent(track.trackid) + '/audio';
            window.bindTrackAudioLink(mp3Link, track);
            content.appendChild(mp3Link);
        }

        if (track.audioLink) {
            var audioLink = document.createElement('a');
            audioLink.className = 'track-file-meta track-audio-link';
            audioLink.href = track.audioLink;
            audioLink.target = '_blank';
            audioLink.rel = 'noopener noreferrer';
            audioLink.textContent = track.audioLink;
            content.appendChild(audioLink);
        }

        var metadata = document.createElement('div');
        metadata.className = 'track-card-meta';
        appendTextElement(metadata, 'span', 'track-downloads-meta', 'Downloads: ' + track.downloadCount);
        window.addTrackRatingMeta(metadata, track);
        if (track.dateUploaded) {
            var uploaded = appendTextElement(metadata, 'time', 'track-uploaded-meta', 'Uploaded: '
                + new Intl.DateTimeFormat(undefined, {dateStyle: 'medium'})
                    .format(new Date(track.dateUploaded)));
            uploaded.dateTime = track.dateUploaded;
        }
        content.appendChild(metadata);

        var actions = document.createElement('div');
        actions.className = 'track-card-actions';
        var download = document.createElement('a');
        download.className = 'download-track-link';
        download.href = downloadUrl;
        download.setAttribute('aria-label', downloadLabel);
        download.textContent = 'Download';
        actions.appendChild(download);
        actions.appendChild(window.createRateTrackButton(track));
        var shareActions = document.createElement('div');
        shareActions.className = 'track-card-share-actions';
        shareActions.appendChild(window.createCopyLinkButton(titleLink.href, track.trackName));
        if (track.audioUri && track.audioUri.trim()) {
            shareActions.appendChild(window.createCopyEmbedButton(track));
        }
        actions.appendChild(shareActions);
        item.appendChild(actions);

        if (options.deletable) {
            item.appendChild(window.createDeleteCardButton('track', track.trackid));
        }

        return item;
    };
}());
