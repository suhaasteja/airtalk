# AirTalk

**Talk face to face with someone who speaks another language. Give them one of your AirPods, and each of you hears the other in your own language.**

<p align="center"><img src="docs/media/airtalk-demo.svg" alt="Animated illustration: an English speaker talks with a Portuguese-speaking landlord, an Italian cook and a Japanese delegate; each person hears the other in their own language, in their own AirPod" width="100%"></p>

## The problem

Translation apps work well for a quick question. They get in the way of a real conversation:

- **You pass the phone back and forth.** Every sentence becomes: speak, wait, hand it over, wait for it to talk, and a short chat drags on.
- **Someone has to read the screen.** That doesn't work for people who can't read well, for older relatives with poor eyesight, or when both of you have your hands full.
- **The good alternatives need extra gear.** Apple's own Live Translation needs *both* people to wear their own AirPods. Translation earbuds are another device to buy and carry.

AirTalk started with a real situation: I rent from a landlord who speaks Brazilian Portuguese, and I speak English. We wanted to actually talk, not take turns with a phone.

## How it works

1. **Pick your two languages** in the app, for example English and Portuguese.
2. **Keep one AirPod and hand the other to the person you're talking with.**
3. **Put the phone between you and talk normally.** Pause briefly after each sentence.

About a second after you finish a sentence, the other person hears it in their language, in their ear. When they answer, you hear them in yours. The screen also shows the conversation as text, with their half turned to face them.

## When it helps

- **Long conversations:** dinner with a partner's family, sorting things out with a landlord, catching up with a neighbor. Nobody hands a phone around.
- **When reading isn't an option:** older relatives, or anyone more comfortable listening than reading.
- **When your hands are busy:** cooking together, fixing something, carrying things.
- **Informal moments between formal ones:** a coffee break at an international meeting, when the interpreters aren't around.

## Private by design

Everything happens on your iPhone. Your conversation is never sent to a server, there's no account to create, and once the languages are downloaded it works without internet. (Builds made for development also keep a diagnostic log of the conversation on the phone itself, to help fix problems; it never leaves the phone unless the developer copies it off.)

## What you need

- An **iPhone with iOS 26** that supports Apple's on-device speech recognition and translation (iPhone 15 Pro was used for testing)
- **One pair of AirPods**
- Two languages that Apple's on-device translation supports, such as English, Portuguese, Spanish, French, German, Italian, Japanese, Korean or Chinese

## Good to know

- **It works best in a quiet place.** The phone's microphone listens to both of you, so loud rooms make it harder to understand who said what.
- **Take turns.** Talking over each other confuses it. There's an optional "hold to talk" button for each person if a conversation gets busy.
- **It's for two people** and two languages at a time.
- **Voices are the phone's built-in voices**, so they're clear but can sound robotic.

## Status

AirTalk is a working personal project. It isn't on the App Store yet; for now it's installed from the source code with Xcode. If you're a developer and want to try it, follow [AGENTS.md](AGENTS.md) (you can also hand that file to an AI coding agent and it will walk you through setup), and see [docs/DEVELOPING.md](docs/DEVELOPING.md) for how it works.

## License

Free and open source under the [MIT License](LICENSE).
