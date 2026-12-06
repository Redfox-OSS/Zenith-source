# Zenith launch on X (Tuesday 8 December 2026)

## What the research says (7 Dec)

- **The Claude Code angle is taken as a headline.** A "Dynamic Island for every Mac, with Claude Code inside" is #5 on Product Hunt today. "Claude Code in the notch" is no longer news on its own, so the post leads with a *feeling* (missing the moment your agent needs you) and a *story* (built in a week, given away free). Never name the other app.
- **AI-coding Mac tools are the hottest lane.** November's Product Hunt top 10 included "run 100 Claude Code sessions like 5"; yesterday a Claude Code focus app was #9. The audience is primed and already following each other.
- **What travels on X right now:** a native video whose first second already shows the magic, one punchy story in the text, and the link in a reply. Lists of features read as ads and die.

## The video

Attach **`out/zenith-x-hook-square.mp4`** (10 s). It opens on Claude Code working in the notch, then "Needs you", then "Done", a timer and the volume HUD. On X, the first second decides whether people keep watching; the full day film starts too slowly for the main post. Keep the 35 s film and the 56 s launch film for the thread and for the quote-post two days later.

## The post

Pick one. All are true: Zenith went from first commit to 1.1.3 in 7 days (28 Nov to 4 Dec), and Apple added the notch in 2021.

**A. The pain (recommended for the AI-coder audience):**

> Claude Code kept waiting for my permission while I was off watching YouTube.
>
> So I spent a week turning my MacBook's notch into a Dynamic Island that taps me on the shoulder.
>
> It's free.

Only post A if the first line is true for you. If it is, make it more specific ("…for 20 minutes…"): specific beats general every time.

**B. The Apple jab (widest reach; invites "Apple should hire you" quote-posts):**

> Apple gave the MacBook a notch in 2021 and never gave it a job.
>
> I gave it one in a week. It's free.

**C. The show-off list (if you'd rather show range):**

> My MacBook's notch now:
>
> – turns orange when Claude Code needs me
> – times my Xcode and Gradle builds
> – sings along with Spotify, word by word
>
> Built it in a week. Free.

Why these beat the old draft: the old one opened with "I didn't want to pay for a notch app" (makes people think of the paid apps, not yours) and listed features with arrows (reads as an ad). Each of these is one idea, readable in two seconds, and ends on "free": the word that makes people repost.

## The thread (your own replies, posted straight away)

1. > It's called Zenith. Free, macOS 15+, best on a MacBook with a notch:
   > debayan.space/zenith

   (Once the site is live. Until then: https://github.com/Redfox-OSS/Zenith/releases/latest. `debayan.space/zenith/download` always goes to the latest release.)

2. > If you live in Claude Code: it shows what each session is doing ("Running a command · 4m"), goes orange when it needs your OK, green when it's done. Click it to jump back.

   Attach: still of the Claude panel. Tag **@claudeai** here only, never in the main post.

3. > Builds too. Xcode works with no setup; Android Studio and Gradle are one click. You get a timer while it builds and a peek when it's done.

4. > And off the clock: the player shows timed lyrics word by word, and Up next from your Spotify queue.

   Attach: still of the lyrics panel.

5. > Native Swift and Core Animation, no Electron. 0.0% CPU and 14 MB of memory at rest. Nothing polls.
   >
   > What should the notch do next? I'm reading every reply.

## Timing and the first hour

- **Post at 7:00–8:00 pm IST (8:30–9:30 am US Eastern).** Tuesday works.
- **Reply to every comment in the first 60 minutes**, with a real sentence, not "thanks!". Replies that get replies are the strongest signal X uses.
- **Line up 10 people who build on Macs** to reply with a real comment (a question, a feature request) in the first 20 minutes. Likes alone barely count.
- **Pin it.** No hashtags in the main post.
- **Reply-guy, the good kind:** for the next 3 days, when a big account posts about Claude Code waiting on permissions or long builds, reply with the 10 s clip and one line. Only where it truly fits; never paste the same reply twice.
- **Two days later:** quote-post your own launch with the 56 s film and a real number ("1,200 downloads in 48 hours").

## Stills for the thread

```sh
cd Marketing/video
npx remotion still ZenithDay out/x-claude.png --frame=1134    # Claude panel
npx remotion still ZenithDay out/x-needs-you.png --frame=1230 # Needs you
npx remotion still ZenithDay out/x-lyrics.png --frame=576     # lyrics
```

## Where else to launch (in this order)

| When | Where | Angle |
|---|---|---|
| Day 1, with X | **r/macapps** | The best-fitting sub. Say you're the developer, and that it's free. Post the day film. |
| Day 1 | **r/ClaudeAI** | Lead with the Claude Code sessions (working, needs you, done). Post the 10 s clip. |
| Day 1 | **LinkedIn, Bluesky, Mastodon, Peerlist** | Repost with the video. LinkedIn loves "built in a week". |
| Day 2–3 | **Show HN** at 8–10 am US Eastern: "Show HN: Zenith – a free Dynamic Island for the MacBook notch" | Lead with how it's built and the performance, not features. Be ready for "is it open source?": free, source not published. |
| Week 2 | **Product Hunt** | See `product-hunt.md`. |
| Saturday | **r/apple** "App Saturday", **r/MacOS** | Strict self-promotion rules; post only where it's allowed. |
| Ongoing | **AlternativeTo**, **MacUpdate**, **Uneed** | Long-tail discovery. |
| Ongoing | **YouTube** (both films) plus a 9:16 cut for Shorts and Reels | Cut the day film down. |
| Ongoing | **Homebrew** in your own tap (`brew install --cask redfox-oss/tap/zenith`) | Use a tap until Zenith is notarised. |
