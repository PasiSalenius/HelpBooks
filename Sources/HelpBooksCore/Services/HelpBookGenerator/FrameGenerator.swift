import Foundation

/// Generates the main frame page with sidebar and content iframe
class FrameGenerator {
    private let sidebarGenerator: SidebarGenerator
    private let sidebarWidth = 250

    init() {
        self.sidebarGenerator = SidebarGenerator()
    }

    /// Generates the main frame page with sidebar and content iframe
    /// - Parameters:
    ///   - project: The help project
    ///   - defaultContentPath: The initial page to load in the iframe (relative path)
    /// - Returns: Complete HTML for the frame page
    func generateFramePage(project: HelpProject, defaultContentPath: String = "index.html") -> String {
        let sidebarHTML = sidebarGenerator.generateSidebar(
            project: project,
            currentPath: defaultContentPath
        )
        let sidebarJS = sidebarGenerator.generateSidebarJavaScript()

        return buildHTML(
            title: project.metadata.helpBookTitle,
            sidebarHTML: sidebarHTML,
            sidebarJS: sidebarJS,
            defaultContentPath: defaultContentPath,
            navigationMode: project.metadata.navigationMode
        )
    }

    // MARK: - HTML Structure

    private func buildHTML(
        title: String,
        sidebarHTML: String,
        sidebarJS: String,
        defaultContentPath: String,
        navigationMode: NavigationMode
    ) -> String {
        let iframeHTML: String
        let historyScript: String
        switch navigationMode {
        case .frame:
            iframeHTML = buildIframe(src: defaultContentPath)
            historyScript = ""
        case .history:
            // The iframe gets its src from the ?page= query parameter, so it is set
            // by an inline script right after the element to avoid loading the
            // default page first.
            iframeHTML = buildIframe(src: nil) + "\n" + buildHistoryBootstrapScript(defaultContentPath: defaultContentPath)
            historyScript = buildHistoryNavigationScript()
        }

        return """
        <!DOCTYPE html>
        <html lang="en">
        \(buildHead(title: title))
        <body>
            \(sidebarHTML)
            \(buildResizeHandle())
            \(iframeHTML)
            \(sidebarJS)
            \(buildHashNavigationScript())
            \(buildNavigationScript())
            \(buildResizeScript())
            \(historyScript)
        </body>
        </html>
        """
    }

    private func buildHead(title: String) -> String {
        """
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <meta name="AppleTitle" content="\(escapeHTML(title))" />
            <meta name="AppleIcon" content="../siteicon.png" />
            <meta name="robots" content="index, anchors" />
            <title>\(escapeHTML(title))</title>
            <link rel="stylesheet" href="../assets/style.css">
            \(buildCSS())
        </head>
        """
    }

    private func buildResizeHandle() -> String {
        """
        <div id="resize-handle"></div>
        """
    }

    private func buildIframe(src: String?) -> String {
        let srcAttribute = src.map { " src=\"\(escapeHTML($0))\"" } ?? ""
        return """
        <iframe id="content-frame" name="content-frame"\(srcAttribute) title="Help Content"></iframe>
        """
    }

    // MARK: - CSS

    private func buildCSS() -> String {
        """
        <style>
        /* Frame Layout */
        body {
            margin: 0;
            padding: 0;
            height: 100vh;
            overflow: hidden;
            display: flex;
        }

        /* Sidebar */
        #help-sidebar {
            flex: 0 0 \(sidebarWidth)px;
            height: 100vh;
            overflow-y: auto;
            scroll-padding-top: var(--header-bar-height);
            overscroll-behavior: none;
            position: relative;
            background: #f5f5f7;
        }

        @media (prefers-color-scheme: dark) {
            #help-sidebar {
                background: #1c1c1e;
            }
        }

        /* Resize Handle */
        #resize-handle {
            flex: 0 0 1px;
            cursor: col-resize;
            background: #d2d2d7;
            position: relative;
            transition: all 0.2s ease;
        }

        #resize-handle:hover,
        body.resizing #resize-handle {
            flex-basis: 3px;
            background: #007aff;
        }

        @media (prefers-color-scheme: dark) {
            #resize-handle {
                background: #38383a;
            }

            #resize-handle:hover,
            body.resizing #resize-handle {
                background: #0a84ff;
            }
        }

        /* Content Frame */
        #content-frame {
            flex: 1;
            border: none;
            height: 100vh;
            width: 100%;
        }

        /* Disable pointer events during resize */
        body.resizing #content-frame {
            pointer-events: none;
        }

        body.resizing {
            cursor: col-resize;
        }

        /* Keyboard focus styling */
        .keyboard-focused {
            outline: 2px solid #007aff;
            outline-offset: -2px;
            background: rgba(0, 122, 255, 0.1);
        }

        @media (prefers-color-scheme: dark) {
            .keyboard-focused {
                outline-color: #0a84ff;
                background: rgba(10, 132, 255, 0.15);
            }
        }
        </style>
        """
    }

    // MARK: - JavaScript

    private func buildNavigationScript() -> String {
        """
        <script>
        (function() {
            'use strict';

            const contentFrame = document.getElementById('content-frame');
            const sidebar = document.getElementById('help-sidebar');

            // Build ordered list of all navigable items (sections and links)
            let orderedItems = [];
            let focusedIndex = -1;

            function buildNavigableItemsList() {
                orderedItems = [];
                // Get all section headers and links in document order
                const sections = sidebar.querySelectorAll('.toc-section-header');
                const links = sidebar.querySelectorAll('a[href]');
                const allElements = [...sections, ...links].filter(el => {
                    if (el.tagName === 'A') {
                        const href = el.getAttribute('href');
                        return href && !href.includes('_index.html');
                    }
                    return true;
                });

                // Sort by document position
                allElements.sort((a, b) => {
                    const position = a.compareDocumentPosition(b);
                    return position & Node.DOCUMENT_POSITION_FOLLOWING ? -1 : 1;
                });

                orderedItems = allElements;
            }

            // Check if an item is visible (not in a collapsed section)
            function isItemVisible(item) {
                let parent = item.parentElement;
                while (parent && parent !== sidebar) {
                    if (parent.classList.contains('toc-section-content')) {
                        const computedStyle = window.getComputedStyle(parent);
                        if (computedStyle.display === 'none') {
                            return false;
                        }
                    }
                    parent = parent.parentElement;
                }
                return true;
            }

            // Update current page highlighting when iframe navigates
            function updateCurrentPageHighlight() {
                try {
                    // Compare full paths: the same filename (e.g. _index.html) can
                    // appear in several sections.
                    const currentPath = contentFrame.contentWindow.location.pathname;

                    // Remove all current-page classes
                    sidebar.querySelectorAll('a.current-page').forEach(link => {
                        link.classList.remove('current-page');
                    });

                    // Add current-page class to matching link
                    let currentLink = null;
                    orderedItems.forEach((item, index) => {
                        if (item.tagName === 'A') {
                            if (new URL(item.href).pathname === currentPath) {
                                item.classList.add('current-page');
                                currentLink = item;
                                focusedIndex = index;

                                // Expand parent sections if collapsed
                                let parent = item.parentElement;
                                while (parent && parent !== sidebar) {
                                    if (parent.classList.contains('toc-section-content')) {
                                        const header = parent.previousElementSibling;
                                        if (header && header.classList.contains('toc-section-header')) {
                                            const isExpanded = header.getAttribute('aria-expanded') === 'true';
                                            if (!isExpanded) {
                                                toggleSection(header);
                                            }
                                        }
                                    }
                                    parent = parent.parentElement;
                                }
                            }
                        }
                    });

                    if (currentLink) {
                        scrollToItem(currentLink);
                    }
                } catch (e) {
                    // Cross-origin access prevented - ignore
                }
            }

            // Scroll item into view
            function scrollToItem(item) {
                const sidebarRect = sidebar.getBoundingClientRect();
                const itemRect = item.getBoundingClientRect();
                const header = sidebar.querySelector('.sidebar-header');
                const visibleTop = header ? header.getBoundingClientRect().bottom : sidebarRect.top;
                const isAbove = itemRect.top < visibleTop;
                const isBelow = itemRect.bottom > sidebarRect.bottom;

                if (isAbove || isBelow) {
                    item.scrollIntoView({ behavior: 'smooth', block: 'center' });
                }
            }

            // Remove keyboard focus from all items
            function clearKeyboardFocus() {
                sidebar.querySelectorAll('.keyboard-focused').forEach(el => {
                    el.classList.remove('keyboard-focused');
                });
            }

            // Set keyboard focus on an item
            function setKeyboardFocus(index) {
                if (index < 0 || index >= orderedItems.length) return;
                clearKeyboardFocus();
                focusedIndex = index;
                const item = orderedItems[index];
                item.classList.add('keyboard-focused');
                scrollToItem(item);
            }

            // Navigate to previous item
            function navigatePrevious() {
                if (focusedIndex < 0) {
                    // Find first visible item
                    for (let i = 0; i < orderedItems.length; i++) {
                        if (isItemVisible(orderedItems[i])) {
                            setKeyboardFocus(i);
                            return;
                        }
                    }
                } else {
                    // Find previous visible item
                    for (let i = focusedIndex - 1; i >= 0; i--) {
                        if (isItemVisible(orderedItems[i])) {
                            setKeyboardFocus(i);
                            return;
                        }
                    }
                }
            }

            // Navigate to next item
            function navigateNext() {
                if (focusedIndex < 0) {
                    // Find first visible item
                    for (let i = 0; i < orderedItems.length; i++) {
                        if (isItemVisible(orderedItems[i])) {
                            setKeyboardFocus(i);
                            return;
                        }
                    }
                } else {
                    // Find next visible item
                    for (let i = focusedIndex + 1; i < orderedItems.length; i++) {
                        if (isItemVisible(orderedItems[i])) {
                            setKeyboardFocus(i);
                            return;
                        }
                    }
                }
            }

            // Collapse focused section
            function collapseFocusedSection() {
                if (focusedIndex < 0) return;
                const item = orderedItems[focusedIndex];
                if (item.classList.contains('toc-section-header') && item.hasAttribute('onclick')) {
                    const isExpanded = item.getAttribute('aria-expanded') === 'true';
                    if (isExpanded) {
                        toggleSection(item);
                    }
                }
            }

            // Expand focused section
            function expandFocusedSection() {
                if (focusedIndex < 0) return;
                const item = orderedItems[focusedIndex];
                if (item.classList.contains('toc-section-header') && item.hasAttribute('onclick')) {
                    const isExpanded = item.getAttribute('aria-expanded') === 'true';
                    if (!isExpanded) {
                        toggleSection(item);
                    }
                }
            }

            // Activate focused item (open link or toggle section)
            function activateFocusedItem() {
                if (focusedIndex < 0) return;
                const item = orderedItems[focusedIndex];
                if (item.tagName === 'A') {
                    if (window.helpBooksNavigate) {
                        window.helpBooksNavigate(item.href);
                    } else {
                        contentFrame.src = item.getAttribute('href');
                    }
                } else if (item.classList.contains('toc-section-header') && item.hasAttribute('onclick')) {
                    toggleSection(item);
                }
            }

            // Handle keyboard navigation
            function handleKeyDown(e) {
                const activeElement = document.activeElement;
                const isInputFocused = activeElement &&
                    (activeElement.tagName === 'INPUT' || activeElement.tagName === 'TEXTAREA');

                if (isInputFocused) return;

                if (e.key === 'ArrowUp') {
                    e.preventDefault();
                    navigatePrevious();
                } else if (e.key === 'ArrowDown') {
                    e.preventDefault();
                    navigateNext();
                } else if (e.key === 'ArrowLeft') {
                    e.preventDefault();
                    collapseFocusedSection();
                } else if (e.key === 'ArrowRight') {
                    e.preventDefault();
                    expandFocusedSection();
                } else if (e.key === 'Enter') {
                    e.preventDefault();
                    activateFocusedItem();
                }
            }

            // Initialize
            buildNavigableItemsList();

            // Listen for iframe navigation
            contentFrame.addEventListener('load', updateCurrentPageHighlight);

            // Update on link clicks in sidebar
            sidebar.addEventListener('click', function(e) {
                if (e.target.tagName === 'A') {
                    setTimeout(updateCurrentPageHighlight, 100);
                }
            });

            // Listen for keyboard navigation
            document.addEventListener('keydown', handleKeyDown);
        })();
        </script>
        """
    }

    private func buildHashNavigationScript() -> String {
        """
        <script>
        (function() {
            'use strict';

            const contentFrame = document.getElementById('content-frame');

            // Check for hash fragment on page load
            function checkHashNavigation() {
                const hash = window.location.hash;
                if (hash && hash.length > 1) {
                    // Remove the # symbol
                    const targetPage = hash.substring(1);
                    // Only hashes naming a page (e.g. #guides/intro.html), not anchors
                    if (!/\\.html?(#|$)/i.test(targetPage)) return;
                    // Load the target page in the iframe
                    contentFrame.src = targetPage;
                    // Clean up the URL by removing the hash (optional)
                    // Using replaceState to avoid triggering a navigation event
                    if (window.history && window.history.replaceState) {
                        window.history.replaceState(null, '', window.location.pathname);
                    }
                }
            }

            // Run on page load
            checkHashNavigation();

            // Also handle hash changes (in case the user navigates back/forward)
            window.addEventListener('hashchange', checkHashNavigation);
        })();
        </script>
        """
    }

    private func buildResizeScript() -> String {
        """
        <script>
        (function() {
            'use strict';

            const sidebar = document.getElementById('help-sidebar');
            const resizeHandle = document.getElementById('resize-handle');
            const body = document.body;

            let isResizing = false;
            let startX = 0;
            let startWidth = 0;

            resizeHandle.addEventListener('mousedown', function(e) {
                isResizing = true;
                startX = e.clientX;
                startWidth = sidebar.offsetWidth;
                body.classList.add('resizing');
                e.preventDefault();
            });

            document.addEventListener('mousemove', function(e) {
                if (!isResizing) return;
                const width = startWidth + (e.clientX - startX);
                const minWidth = 180;
                const maxWidth = 500;
                const constrainedWidth = Math.max(minWidth, Math.min(maxWidth, width));
                sidebar.style.flexBasis = constrainedWidth + 'px';
            });

            document.addEventListener('mouseup', function() {
                if (isResizing) {
                    isResizing = false;
                    body.classList.remove('resizing');
                }
            });
        })();
        </script>
        """
    }

    // MARK: - Frame Redirects

    /// Adds a script to every topic page in `lprojURL` that, when the page is
    /// opened on its own (e.g. from a Help Viewer search result), reloads it
    /// inside the frame page so the sidebar is shown.
    func injectFrameRedirects(in lprojURL: URL, framePageName: String = "index.html") throws {
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(at: lprojURL, includingPropertiesForKeys: [.isRegularFileKey]) else {
            return
        }
        let excluded: Set<String> = [framePageName, "toc.html"]
        let rootPath = lprojURL.standardizedFileURL.path

        for case let fileURL as URL in enumerator {
            guard fileURL.pathExtension.lowercased() == "html" else { continue }
            let filePath = fileURL.standardizedFileURL.path
            guard filePath.hasPrefix(rootPath + "/") else { continue }
            let relativePath = String(filePath.dropFirst(rootPath.count + 1))
            if excluded.contains(relativePath) { continue }

            var html = try String(contentsOf: fileURL, encoding: .utf8)
            let depth = relativePath.split(separator: "/").count - 1
            let script = buildFrameRedirectScript(
                pagePath: relativePath,
                framePagePath: String(repeating: "../", count: depth) + framePageName
            )
            guard let insertAt = redirectInsertionPoint(in: html) else { continue }
            html.insert(contentsOf: script, at: insertAt)
            try html.write(to: fileURL, atomically: true, encoding: .utf8)
        }
    }

    /// After `<meta charset>` if present, otherwise right after `<head>`.
    private func redirectInsertionPoint(in html: String) -> String.Index? {
        guard let headRange = html.range(of: "<head>", options: .caseInsensitive) else { return nil }
        if let charsetRange = html.range(of: #"<meta charset="[^"]*"\s*/?>"#, options: [.regularExpression, .caseInsensitive], range: headRange.upperBound..<html.endIndex) {
            return charsetRange.upperBound
        }
        return headRange.upperBound
    }

    private func buildFrameRedirectScript(pagePath: String, framePagePath: String) -> String {
        """
        <script>(function(){if(window.top!==window.self)return;window.location.replace('\(escapeJS(framePagePath))?page='+encodeURIComponent('\(escapeJS(pagePath))'+window.location.hash));})();</script>
        """
    }

    // MARK: - History Navigation Mode

    /// Runs right after the iframe element: picks the page from `?page=`, and
    /// restores the sidebar state before first paint.
    private func buildHistoryBootstrapScript(defaultContentPath: String) -> String {
        """
        <script>
        (function() {
            'use strict';
            const contentFrame = document.getElementById('content-frame');
            const sidebar = document.getElementById('help-sidebar');
            const params = new URLSearchParams(window.location.search);
            const page = params.get('page');
            // Only accept relative paths inside the book
            const isSafe = page && !/^[a-z][a-z0-9+.-]*:/i.test(page) && !page.startsWith('/') && !page.startsWith('//');
            contentFrame.src = isSafe ? page : '\(escapeJS(defaultContentPath))';

            // Restore sidebar state saved before the previous navigation
            let state = null;
            try { state = JSON.parse(localStorage.getItem('helpbooks-sidebar-state') || 'null'); } catch (e) {}
            if (!state) return;
            const headers = sidebar.querySelectorAll('.toc-section-header');
            headers.forEach(function(header, index) {
                if (!(state.collapsed && state.collapsed[index])) return;
                const content = header.parentElement.querySelector('.toc-section-content');
                if (!content) return;
                header.setAttribute('aria-expanded', 'false');
                const disclosure = header.querySelector('.disclosure-button');
                if (disclosure) disclosure.textContent = '\\u25B6';
                content.style.display = 'none';
            });
            if (state.width) sidebar.style.flexBasis = state.width;
            sidebar.scrollTop = state.scroll || 0;
        })();
        </script>
        """
    }

    /// Turns sidebar and in-content link clicks into top-level navigations to
    /// `index.html?page=…` so the Help Viewer records them in its history.
    private func buildHistoryNavigationScript() -> String {
        """
        <script>
        (function() {
            'use strict';
            const STATE_KEY = 'helpbooks-sidebar-state';
            const contentFrame = document.getElementById('content-frame');
            const sidebar = document.getElementById('help-sidebar');
            const framePagePath = window.location.pathname;
            const bookRoot = framePagePath.substring(0, framePagePath.lastIndexOf('/') + 1);

            function saveSidebarState() {
                try {
                    const headers = sidebar.querySelectorAll('.toc-section-header');
                    localStorage.setItem(STATE_KEY, JSON.stringify({
                        scroll: sidebar.scrollTop,
                        width: sidebar.style.flexBasis || '',
                        collapsed: Array.prototype.map.call(headers, function(h) {
                            return h.getAttribute('aria-expanded') === 'false';
                        })
                    }));
                } catch (e) {}
            }

            // Returns the page path relative to the frame page, or null if the URL
            // points outside the book (or is the frame page itself).
            function bookRelativePath(url) {
                let target;
                try { target = new URL(url, window.location.href); } catch (e) { return null; }
                if (target.protocol !== window.location.protocol || target.host !== window.location.host) return null;
                if (!target.pathname.startsWith(bookRoot) || target.pathname === framePagePath) return null;
                return decodeURIComponent(target.pathname.substring(bookRoot.length)) + target.hash;
            }

            function navigate(url) {
                const page = bookRelativePath(url);
                if (page === null) return false;
                saveSidebarState();
                window.location.href = framePagePath + '?page=' + encodeURIComponent(page);
                return true;
            }
            window.helpBooksNavigate = navigate;

            function isPlainClick(e) {
                return e.button === 0 && !e.metaKey && !e.ctrlKey && !e.shiftKey && !e.altKey;
            }

            // Sidebar links (capture phase, before the existing handlers)
            sidebar.addEventListener('click', function(e) {
                const link = e.target.closest && e.target.closest('a[href]');
                if (!link || !isPlainClick(e)) return;
                if (navigate(link.href)) {
                    e.preventDefault();
                    e.stopPropagation();
                }
            }, true);

            // Links inside the content page
            contentFrame.addEventListener('load', function() {
                let doc;
                try { doc = contentFrame.contentDocument; } catch (e) { return; }
                if (!doc) return;
                doc.addEventListener('click', function(e) {
                    const link = e.target.closest && e.target.closest('a[href]');
                    if (!link || !isPlainClick(e) || link.target === '_blank') return;
                    const href = link.getAttribute('href') || '';
                    if (href.startsWith('#')) return; // in-page anchor
                    if (navigate(link.href)) e.preventDefault();
                }, true);
            });

            let scrollTimer = null;
            sidebar.addEventListener('scroll', function() {
                clearTimeout(scrollTimer);
                scrollTimer = setTimeout(saveSidebarState, 150);
            });
            document.addEventListener('mouseup', saveSidebarState); // after resizing
            window.addEventListener('pagehide', saveSidebarState);
        })();
        </script>
        """
    }

    // MARK: - Utilities

    private func escapeJS(_ string: String) -> String {
        string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "<", with: "\\u003C")
    }

    private func escapeHTML(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
