# CampusMarket authentication setup

The signup and login pages use Supabase Auth. The project URL and publishable/anon key are public browser credentials; never put a Supabase service-role key in this website.

1. Create a Supabase project and open **Project Settings → API**.
2. Copy the project URL and publishable key (or legacy anon key) into `auth-config.js`.
3. In **Authentication → Sign In / Providers → Email**, enable email/password sign-in and turn **Confirm email** off. Supabase only returns an active session after signup when email confirmation is disabled.
4. In **Authentication → URL Configuration**, set the Site URL to the website's real origin. Email redirect URLs are not needed for this direct-sign-in flow.
5. Serve the files over HTTP(S), such as with VS Code Live Server. Do not open them as `file://` pages. Supabase's Site URL should match the served website's origin.

With **Confirm email** disabled, a successful signup signs the user in immediately and returns them to the page they requested. Signup saves the entered display name to the user's `display_name` metadata; welcome greetings use that name rather than the email address. This means Supabase does not verify that the person controls the email address they entered. If signup does not return a session, check that the setting is off; existing users should choose **Log in**.

The cart and checkout are still a front-end demo; purchases are not processed. Listing access is enforced by the database and storage policies below, not only by browser-side checks.

## Product listings and image uploads

1. In the Supabase dashboard, open **SQL Editor**, paste the full contents of `supabase-listings.sql`, and run it. This creates the listings, private conversations, receipt storage, and access policies. Re-run it after app schema updates.
2. Keep the project URL and publishable/anon key configured in `auth-config.js`.
3. Use **Sell an item** to add the listing name, description, price, bank name, 10-digit account number, and product image. The product image is stored in the public `Campus Market` bucket; the seller's bank details are stored separately and only visible to the seller and buyers with a conversation for that listing.
4. Open **Start Shopping** to browse every active listing. Search matches item names. Select a product to see its details and message the seller. When signed in as the seller, select **Sold** after an item is bought; it is marked inactive in Supabase and removed from the shop.
5. Buyers and sellers can continue in **Inbox**. Receipt images are stored in the private `payment-receipts` bucket and can only be accessed by participants in that listing's conversation.

The SQL setup restricts listing updates to the status column and owning seller, and provides a seller-checked database function for marking listings sold. The `Campus Market` bucket makes product images publicly viewable; its upload, update, and delete policies restrict writes to the authenticated seller's own user-id folder. Public listing reads are limited to active items. Payment receipt images are private; sellers must independently confirm that a payment has arrived with their bank—a receipt image alone does not confirm payment. This demo does not process payments or include listing moderation.
