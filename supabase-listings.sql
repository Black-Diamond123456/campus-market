create table if not exists public.product_listings (
    id uuid primary key default gen_random_uuid(),
    seller_id uuid not null references auth.users (id) on delete cascade,
    name text not null check (char_length(btrim(name)) between 1 and 80),
    description text not null default '' check (char_length(description) <= 1000),
    price numeric(12, 2) not null check (price > 0),
    image_path text not null,
    status text not null default 'active' check (status in ('active', 'sold', 'removed')),
    created_at timestamptz not null default now()
);

do $$
begin
    if not exists (
        select 1
        from pg_constraint
        where conname = 'product_listings_status_check'
            and conrelid = 'public.product_listings'::regclass
            and pg_get_constraintdef(oid) like '%sold%'
    ) then
        alter table public.product_listings
            drop constraint if exists product_listings_status_check;
        alter table public.product_listings
            add constraint product_listings_status_check
            check (status in ('active', 'sold', 'removed'));
    end if;
end
$$;

alter table public.product_listings
    add column if not exists description text not null default '';

do $$
begin
    if not exists (
        select 1
        from pg_constraint
        where conname = 'product_listings_description_length_check'
            and conrelid = 'public.product_listings'::regclass
    ) then
        alter table public.product_listings
            add constraint product_listings_description_length_check
            check (char_length(description) <= 1000);
    end if;
end
$$;

alter table public.product_listings enable row level security;

grant select on public.product_listings to anon, authenticated;
grant insert, delete on public.product_listings to authenticated;
revoke update on public.product_listings from authenticated;
revoke update (id, seller_id, name, description, price, image_path, status, created_at)
    on public.product_listings from authenticated;
grant update (status) on public.product_listings to authenticated;

drop policy if exists "Anyone can browse active listings" on public.product_listings;
create policy "Anyone can browse active listings"
    on public.product_listings
    for select
    to anon, authenticated
    using (status = 'active');

drop policy if exists "Sellers can create their own listings" on public.product_listings;
create policy "Sellers can create their own listings"
    on public.product_listings
    for insert
    to authenticated
    with check (
        seller_id = (select auth.uid())
        and split_part(image_path, '/', 1) = (select auth.uid()::text)
    );

drop policy if exists "Sellers can update their own listings" on public.product_listings;
create policy "Sellers can update their own listings"
    on public.product_listings
    for update
    to authenticated
    using (seller_id = (select auth.uid()))
    with check (seller_id = (select auth.uid()));

create or replace function public.mark_product_listing_sold(p_listing_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.product_listings
    set status = 'sold'
    where id = p_listing_id
        and seller_id = (select auth.uid())
        and status = 'active';

    if not found then
        raise exception 'Listing is not active or is not owned by the current user.'
            using errcode = '42501';
    end if;
end
$$;

revoke all on function public.mark_product_listing_sold(uuid) from public, anon, authenticated;
grant execute on function public.mark_product_listing_sold(uuid) to authenticated;
notify pgrst, 'reload schema';

drop policy if exists "Sellers can delete their own listings" on public.product_listings;
create policy "Sellers can delete their own listings"
    on public.product_listings
    for delete
    to authenticated
    using (seller_id = (select auth.uid()));

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
    'Campus Market',
    'Campus Market',
    true,
    5242880,
    array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Sellers can upload their own product images" on storage.objects;
create policy "Sellers can upload their own product images"
    on storage.objects
    for insert
    to authenticated
    with check (
        bucket_id = 'Campus Market'
        and (storage.foldername(name))[1] = (select auth.uid()::text)
    );

drop policy if exists "Sellers can replace their own product images" on storage.objects;
create policy "Sellers can replace their own product images"
    on storage.objects
    for update
    to authenticated
    using (
        bucket_id = 'Campus Market'
        and (storage.foldername(name))[1] = (select auth.uid()::text)
    )
    with check (
        bucket_id = 'Campus Market'
        and (storage.foldername(name))[1] = (select auth.uid()::text)
    );

drop policy if exists "Sellers can remove their own product images" on storage.objects;
create policy "Sellers can remove their own product images"
    on storage.objects
    for delete
    to authenticated
    using (
        bucket_id = 'Campus Market'
        and (storage.foldername(name))[1] = (select auth.uid()::text)
    );

create table if not exists public.listing_conversations (
    id uuid primary key default gen_random_uuid(),
    listing_id uuid not null references public.product_listings (id) on delete cascade,
    buyer_id uuid not null references auth.users (id) on delete cascade,
    seller_id uuid not null references auth.users (id) on delete cascade,
    created_at timestamptz not null default now(),
    constraint listing_conversations_distinct_users check (buyer_id <> seller_id),
    constraint listing_conversations_unique_buyer unique (listing_id, buyer_id)
);

alter table public.listing_conversations enable row level security;
grant select, insert on public.listing_conversations to authenticated;

drop policy if exists "Conversation participants can view their conversations" on public.listing_conversations;
create policy "Conversation participants can view their conversations"
    on public.listing_conversations
    for select
    to authenticated
    using ((select auth.uid()) in (buyer_id, seller_id));

drop policy if exists "Buyers can start conversations for active listings" on public.listing_conversations;
create policy "Buyers can start conversations for active listings"
    on public.listing_conversations
    for insert
    to authenticated
    with check (
        buyer_id = (select auth.uid())
        and exists (
            select 1
            from public.product_listings listing
            where listing.id = listing_id
                and listing.seller_id = seller_id
                and listing.status = 'active'
                and listing.seller_id <> (select auth.uid())
        )
    );

create table if not exists public.listing_payment_details (
    listing_id uuid primary key references public.product_listings (id) on delete cascade,
    seller_id uuid not null references auth.users (id) on delete cascade,
    bank_name text not null check (char_length(btrim(bank_name)) between 1 and 80),
    account_number text not null check (account_number ~ '^[0-9]{10}$'),
    created_at timestamptz not null default now()
);

alter table public.listing_payment_details enable row level security;
grant select, insert, update, delete on public.listing_payment_details to authenticated;

drop policy if exists "Sellers and conversation buyers can view listing payment details" on public.listing_payment_details;
create policy "Sellers and conversation buyers can view listing payment details"
    on public.listing_payment_details
    for select
    to authenticated
    using (
        seller_id = (select auth.uid())
        or exists (
            select 1
            from public.listing_conversations conversation
            where conversation.listing_id = listing_payment_details.listing_id
                and (select auth.uid()) in (conversation.buyer_id, conversation.seller_id)
        )
    );

drop policy if exists "Sellers can add payment details to their own listings" on public.listing_payment_details;
create policy "Sellers can add payment details to their own listings"
    on public.listing_payment_details
    for insert
    to authenticated
    with check (
        seller_id = (select auth.uid())
        and exists (
            select 1
            from public.product_listings listing
            where listing.id = listing_id
                and listing.seller_id = (select auth.uid())
        )
    );

drop policy if exists "Sellers can update payment details on their own listings" on public.listing_payment_details;
create policy "Sellers can update payment details on their own listings"
    on public.listing_payment_details
    for update
    to authenticated
    using (seller_id = (select auth.uid()))
    with check (
        seller_id = (select auth.uid())
        and exists (
            select 1
            from public.product_listings listing
            where listing.id = listing_id
                and listing.seller_id = (select auth.uid())
        )
    );

drop policy if exists "Sellers can delete payment details on their own listings" on public.listing_payment_details;
create policy "Sellers can delete payment details on their own listings"
    on public.listing_payment_details
    for delete
    to authenticated
    using (seller_id = (select auth.uid()));

create table if not exists public.listing_messages (
    id uuid primary key default gen_random_uuid(),
    conversation_id uuid not null references public.listing_conversations (id) on delete cascade,
    sender_id uuid not null references auth.users (id) on delete cascade,
    body text check (body is null or char_length(btrim(body)) <= 4000),
    receipt_path text,
    created_at timestamptz not null default now(),
    constraint listing_messages_have_content check (
        nullif(btrim(body), '') is not null or receipt_path is not null
    )
);

create index if not exists listing_messages_conversation_created_idx
    on public.listing_messages (conversation_id, created_at);

alter table public.listing_messages enable row level security;
grant select, insert on public.listing_messages to authenticated;

drop policy if exists "Conversation participants can view messages" on public.listing_messages;
create policy "Conversation participants can view messages"
    on public.listing_messages
    for select
    to authenticated
    using (
        exists (
            select 1
            from public.listing_conversations conversation
            where conversation.id = conversation_id
                and (select auth.uid()) in (conversation.buyer_id, conversation.seller_id)
        )
    );

drop policy if exists "Participants can send messages in their conversations" on public.listing_messages;
create policy "Participants can send messages in their conversations"
    on public.listing_messages
    for insert
    to authenticated
    with check (
        sender_id = (select auth.uid())
        and (
            receipt_path is null
            or (
                split_part(receipt_path, '/', 1) = conversation_id::text
                and split_part(receipt_path, '/', 2) = (select auth.uid()::text)
            )
        )
        and exists (
            select 1
            from public.listing_conversations conversation
            where conversation.id = conversation_id
                and (select auth.uid()) in (conversation.buyer_id, conversation.seller_id)
        )
    );

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
    'payment-receipts',
    'payment-receipts',
    false,
    5242880,
    array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Participants can upload receipts in their conversations" on storage.objects;
create policy "Participants can upload receipts in their conversations"
    on storage.objects
    for insert
    to authenticated
    with check (
        bucket_id = 'payment-receipts'
        and (storage.foldername(name))[2] = (select auth.uid()::text)
        and exists (
            select 1
            from public.listing_conversations conversation
            where conversation.id::text = (storage.foldername(name))[1]
                and (select auth.uid()) in (conversation.buyer_id, conversation.seller_id)
        )
    );

drop policy if exists "Participants can view receipts in their conversations" on storage.objects;
create policy "Participants can view receipts in their conversations"
    on storage.objects
    for select
    to authenticated
    using (
        bucket_id = 'payment-receipts'
        and exists (
            select 1
            from public.listing_conversations conversation
            where conversation.id::text = (storage.foldername(name))[1]
                and (select auth.uid()) in (conversation.buyer_id, conversation.seller_id)
        )
    );

drop policy if exists "Uploaders can delete their own receipts" on storage.objects;
create policy "Uploaders can delete their own receipts"
    on storage.objects
    for delete
    to authenticated
    using (
        bucket_id = 'payment-receipts'
        and (storage.foldername(name))[2] = (select auth.uid()::text)
        and exists (
            select 1
            from public.listing_conversations conversation
            where conversation.id::text = (storage.foldername(name))[1]
                and (select auth.uid()) in (conversation.buyer_id, conversation.seller_id)
        )
    );

do $$
begin
    if not exists (
        select 1
        from pg_publication_tables
        where pubname = 'supabase_realtime'
            and schemaname = 'public'
            and tablename = 'listing_messages'
    ) then
        alter publication supabase_realtime add table public.listing_messages;
    end if;
end
$$;
