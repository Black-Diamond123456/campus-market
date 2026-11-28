(function () {
    const config = window.CAMPUSMARKET_SUPABASE;
    const sdk = window.supabase;
    const hasConfig = config
        && config.url
        && config.anonKey
        && !config.url.startsWith("YOUR_")
        && !config.anonKey.startsWith("YOUR_");
    const client = hasConfig && sdk
        ? sdk.createClient(config.url, config.anonKey, {
            auth: {
                flowType: "pkce",
                autoRefreshToken: true,
                persistSession: true,
                detectSessionInUrl: true
            }
        })
        : null;

    function safeNextPath(path) {
        return path === "sell.html" || path === "shop.html" || path === "messages.html" || path === "index.html" ? path : "index.html";
    }

    function authUrl(mode, nextPath) {
        const url = new URL("auth.html", window.location.href);
        url.searchParams.set("mode", mode === "login" ? "login" : "signup");
        url.searchParams.set("next", safeNextPath(nextPath));
        return url.href;
    }

    async function getUser() {
        if (!client) {
            const reason = !sdk
                ? "The Supabase client could not load. Check your internet connection and reload."
                : "Authentication is not configured. Add your Supabase project URL and publishable key to auth-config.js.";
            return { user: null, error: new Error(reason) };
        }

        const { data, error } = await client.auth.getSession();
        if (error) return { user: null, error };

        return { user: data.session ? data.session.user : null, error: null };
    }

    function displayNameForUser(user) {
        const metadata = user && user.user_metadata;
        const displayName = metadata && typeof metadata.display_name === "string"
            ? metadata.display_name.trim()
            : "";
        return displayName || "there";
    }

    window.CampusMarketAuth = {
        client,
        configured: Boolean(client),
        authUrl,
        displayNameForUser,
        getUser
    };
})();
