<p align="center">
  <img src="screenshots/mascot-happy.webp" width="120" alt="Mise mascot">
</p>

<h1 align="center">Mise</h1>

<p align="center">
  <b>Every recipe you save. Finally cooked.</b><br>
  Turn cooking videos into real recipes, know what's in your kitchen, plan the week, shop once, cook hands-free.
</p>

<p align="center">
  <a href="https://github.com/Asta39/mise/releases/latest/download/mise.apk"><img src="https://img.shields.io/badge/Download-Android%20APK-141414?style=for-the-badge&logo=android&logoColor=F0A830" alt="Download for Android"></a>
  <a href="https://github.com/Asta39/mise/releases/latest"><img src="https://img.shields.io/github/v/release/Asta39/mise?style=for-the-badge&color=F0A830&labelColor=141414" alt="Latest release"></a>
</p>

<p align="center">
  <img src="screenshots/phone-recipe.webp" width="24%" alt="A saved recipe">
  <img src="screenshots/phone-home.webp" width="24%" alt="Home">
  <img src="screenshots/phone-cook.webp" width="24%" alt="Cook mode">
  <img src="screenshots/phone-wrapped-hero.webp" width="24%" alt="Wrapped">
</p>

## What it does

Mise is a personal recipe app for Android. You send it the videos you keep saving, and it gives you back something you can actually cook from: quantities, a method, a shopping list and a plan.

It runs on your phone. No account, no ads, no server holding your recipes.

## Features

### Save from anywhere

<img src="screenshots/phone-recipe.webp" width="230" align="right" alt="A recipe saved from Instagram">

- **Video to recipe.** Share a TikTok, Instagram or YouTube video to Mise. It watches, listens and reads the caption, then writes the ingredients and method.
- **Recipe sites, cookbook pages and screenshots** work too. Scan a page with the camera or pick a photo.
- **Share five in a row.** Imports queue up and finish in the background.
- **A whole TikTok creator at once.** Paste their profile link and pick the recipes you want. Instagram doesn't allow this, so share reels one by one and they queue up.
- **No doubles.** Mise spots a look-alike before saving the same dish twice.

<br clear="right">

### The recipe page

<img src="screenshots/phone-method.webp" width="230" align="right" alt="Method with step timers">

- **Scale it.** Change the portions and every quantity follows.
- **Metric or original** units, one tap apart.
- **A timer on every step,** and a photo for each step pulled from the video.
- **Remix.** A Kenyan twist, cheaper, vegetarian, quicker. The original stays next to it.
- **No method in the video?** Mise writes one you can edit.

<br clear="right">

### Nutrition

<img src="screenshots/card-nutrition.webp" width="420" alt="Nutrition panel">

Calories per serving with protein, carbs and fat, plus fibre, sugar and salt. Worked out from the ingredients, with estimates marked and assumptions shown.

### Cook mode

<img src="screenshots/phone-cook.webp" width="230" align="right" alt="Cook mode">

- **One step at a time,** in type you can read from across the counter.
- **Hands-free.** Say *next*, *back*, *repeat* or *start the timer*.
- **Timers keep running** when you move on.
- **Volume keys move steps,** and the screen stays on.
- **Cook a full meal.** Pick the dishes and when you want to eat. Mise staggers the start times so everything lands together.

<br clear="right">

### Your kitchen

- **Fill it from a photo.** Snap the fridge, a market bag or a receipt and Mise lists the food it sees.
- **Cook from what you have.** Every recipe shows how much of it is already at home.

### Ask Mise

<img src="screenshots/phone-ask.webp" width="230" align="right" alt="Ask Mise chat">

- Ask out loud or type. Answers come from your own recipes and your own kitchen.
- **It acts:** adds to the plan, puts things on the list, starts cooking.
- **Show it a photo** of a plate, a vegetable or a label.

<br clear="right">

### Plan and shop

<p>
  <img src="screenshots/phone-plan.webp" width="24%" alt="Weekly plan">
  <img src="screenshots/phone-grocery.webp" width="24%" alt="Grocery list">
  <img src="screenshots/phone-shopping.webp" width="24%" alt="Shopping mode">
  <img src="screenshots/phone-library.webp" width="24%" alt="Library">
</p>

- **Plan my week** fills breakfast, lunch and dinner around what's on your shelf.
- **One grocery list,** minus what you already have, grouped by shop.
- **Prices and a budget** in shillings, with a running total.
- **Shopping mode.** Big rows for one thumb and a basket total at the bottom.
- **Cheapest first.** Filter recipes by what costs least to cook this week.

### Snap your meal

<p>
  <img src="screenshots/phone-log-dish.webp" width="24%" alt="Log what you cooked">
  <img src="screenshots/phone-cooked.webp" width="24%" alt="Cooked in November">
</p>

Take a photo of the plate and Mise works out the dish, matching it to a saved or planned recipe. Something new gets its own card. Every meal lands on a monthly calendar with its photo, your most cooked dishes and a cook log.

### Wrapped

<p>
  <img src="screenshots/phone-wrapped-cover.webp" width="24%" alt="Wrapped cover">
  <img src="screenshots/phone-wrapped-hero.webp" width="24%" alt="Hero ingredient">
  <img src="screenshots/phone-wrapped-dish.webp" width="24%" alt="Dish of the week">
  <img src="screenshots/phone-wrapped-time.webp" width="24%" alt="Time at the stove">
</p>

Every week and every year: your hero ingredient, the dish you kept going back to, and the time you spent at the stove.

### Share

<img src="screenshots/card-share.webp" width="260" align="right" alt="Recipe share card">

- **A card worth sending,** with the photo and every ingredient written out, sized for stories or posts.
- **Send as text** for the group chat.
- **Send to another Mise.** A small `.mise` file opens straight into their library.

<br clear="right">

### And the small things

Dark mode · home screen widget · backup and restore · collections and search · leftovers · a dinner reminder if you want one.

## Install

1. Download [`mise.apk`](https://github.com/Asta39/mise/releases/latest/download/mise.apk) on your Android phone.
2. Open the file. Android asks once to let your browser install apps. Allow it, then tap **Install**.
3. Open Mise, go to **Settings**, and paste a free [Groq](https://console.groq.com/keys) API key.
4. Share your first cooking video to Mise.

**Requirements:** Android 7.0 or newer, 64-bit ARM (almost every phone from the last several years). The download is large because the video tools are bundled inside.

## Privacy

- Your recipes, kitchen, plans and history are stored on your phone.
- There is no account and no Mise server.
- Reading videos and writing recipes is done by Groq using **your own** API key. Audio, frames and text from the recipes you import are sent to Groq for that.
- Photos used to fill the kitchen are read and then deleted.

## Built with

Flutter · Groq (speech, vision and text models) · yt-dlp and ffmpeg on-device

---

<p align="center">Made in Nairobi by Ian Love</p>
