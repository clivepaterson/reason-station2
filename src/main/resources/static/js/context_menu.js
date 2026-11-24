(function() {
    var menu;
    var trigger;

    function close(restoreFocus) {
        if (!menu || menu.hidden) {
            return;
        }
        menu.hidden = true;
        var previousTrigger = trigger;
        trigger = null;
        previousTrigger.setAttribute('aria-expanded', 'false');
        if (restoreFocus && previousTrigger.isConnected) {
            previousTrigger.focus();
        }
    }

    function initialize() {
        menu = document.createElement('div');
        menu.id = 'site-context-menu';
        menu.className = 'catalog-context-menu';
        menu.setAttribute('role', 'menu');
        menu.hidden = true;
        document.body.appendChild(menu);
        menu.addEventListener('click', function(event) {
            if (event.target.closest('[role="menuitem"]:not(:disabled)')) {
                close(true);
            }
        });
        menu.addEventListener('keydown', function(event) {
            var items = Array.from(menu.querySelectorAll('[role="menuitem"]:not(:disabled)'));
            var index = items.indexOf(document.activeElement);
            if (event.key === 'ArrowDown' || event.key === 'ArrowUp'
                    || event.key === 'Home' || event.key === 'End') {
                event.preventDefault();
                var next = event.key === 'Home' ? 0 : event.key === 'End' ? items.length - 1
                    : (index + (event.key === 'ArrowDown' ? 1 : -1) + items.length) % items.length;
                items[next].focus();
            } else if (event.key === 'Escape') {
                event.preventDefault();
                close(true);
            } else if (event.key === 'Tab') {
                close(true);
            } else if (event.key === ' ' && document.activeElement.tagName === 'A') {
                event.preventDefault();
                document.activeElement.click();
            }
        });
        document.addEventListener('pointerdown', function(event) {
            if (!menu.contains(event.target)) {
                close(false);
            }
        });
        document.addEventListener('focusin', function(event) {
            if (!menu.contains(event.target)) {
                close(false);
            }
        });
        document.addEventListener('contextmenu', function(event) {
            if (!menu.contains(event.target) && !(trigger && trigger.contains(event.target))) {
                close(false);
            }
        });
        document.addEventListener('scroll', function(event) {
            if (!menu.contains(event.target)) {
                close(false);
            }
        }, true);
        window.addEventListener('resize', function() { close(false); });
        window.addEventListener('blur', function() { close(false); });
        window.addEventListener('popstate', function() { close(false); });
    }

    window.closeContextMenu = close;

    window.showContextMenu = function(event, source, label, items) {
        if (!items.length) {
            return;
        }
        event.preventDefault();
        if (!menu) {
            initialize();
        }
        close(false);
        trigger = source;
        trigger.setAttribute('aria-expanded', 'true');
        trigger.setAttribute('aria-controls', menu.id);
        menu.replaceChildren();
        menu.setAttribute('aria-label', label);
        items.forEach(function(item) {
            item.classList.add('catalog-context-menu-item');
            item.setAttribute('role', 'menuitem');
            item.tabIndex = -1;
            menu.appendChild(item);
        });
        menu.hidden = false;
        menu.style.left = '0';
        menu.style.top = '0';
        var bounds = source.getBoundingClientRect();
        var keyboard = event.type === 'keydown' || (event.clientX === 0 && event.clientY === 0);
        var x = keyboard ? bounds.left : event.clientX;
        var y = keyboard ? bounds.bottom : event.clientY;
        menu.style.left = Math.max(8, Math.min(x, window.innerWidth - menu.offsetWidth - 8)) + 'px';
        menu.style.top = Math.max(8, Math.min(y, window.innerHeight - menu.offsetHeight - 8)) + 'px';
        menu.firstElementChild.focus({preventScroll: true});
    };
})();
