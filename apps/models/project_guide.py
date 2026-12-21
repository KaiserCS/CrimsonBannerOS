# SPDX-License-Identifier: GPL-3.0-or-later
"""Offline sources for Voice Assistant."""
import re

from guide_readings import READINGS, Reading

SYSTEM = (
    "For claims about the project or the authors below, use only the "
    "supplied material. Only PRINCIPLES.md establishes project policy. Historical reading notes are "
    "paraphrases of an author's views. Attribute them by name. Never quote a note as original wording "
    "or infer project policy from it. Distinguish adopted policy, open questions, and "
    "any practical suggestion you make. Do not present a suggestion as a decision. If the sources "
    "do not answer, say so. The project supplies references separately; do not invent citations. "
    "Do not claim authority or take actions. Do not ask for names, individual worker records, "
    "credentials or other private material. Respect disagreement and do not use slogans."
)

# Section labels and exact passages from PRINCIPLES.md. Keep this list narrow and review edits
# against that file. Never accept a document or a path from a caller.
SECTIONS = (
    (4, "Build and verify without the platforms",
     ("self reliance", "self reliant", "offline", "without the internet", "without github",
      "vendor", "cloud", "build", "reproducibility", "dependency", "dependencies"),
     ("A member with local sources, tools and required packages should be able to build and check the desktop offline.",
      "Normal stable publication verifies the remote tag and requires GitHub workflow evidence.",
      "Local repository generation with `--local` does not establish equivalent release evidence.")),
    (5, "Nothing reports home",
     ("telemetry", "privacy", "reports home", "crash reports", "analytics", "cloud account",
      "collect data", "collect my data", "crash logs", "reporting", "network", "online"),
     ("No telemetry, analytics or automatic crash reports leave the machine.",
      "No external account or cloud service is required for ordinary local use.",
      "Enabling a service never authorises unrelated collection.",
      "Let users inspect diagnostic reports and decide whether to share them.")),
    (8, "Who decides, and who holds the keys",
     ("who decides", "authority", "governance", "succession", "appeal", "appeals",
      "maintainer", "ai", "decision", "decide", "who holds the keys", "signing authority", "who signs"),
     ("Under the arrangement recorded on 27 Nov 2026, the head of the Digital Infrastructure Committee "
      "decides what enters the official distribution, which exceptions stand and what the project signs "
      "while the committee is small.",
      "The Vanguard appoints maintainers.",
      "The head currently holds signing responsibility.",
      "The threshold, electorate, majority, appointment and recall of the head, appeals, emergency powers and "
      "succession procedure remain open for Party determination.",
      "AI tools may propose work but have no decision or signing authority.")),
    (9, "The mass line: suggestions are always welcome",
     ("mass line", "feedback", "suggestion", "suggestions", "falling behind", "team", "worker feedback",
      "overloaded", "workload", "bottleneck", "participation", "workers"),
     ("Learn from the actual conditions of work through voluntary conversations, Messenger and issues.",
      "Record the need, discuss a response with those affected and return the proposed solution for practical use.",
      "Answer every suggestion with adoption, deferral or rejection and the reason.",
      "Never substitute involuntary measurement for participation.")),
    (12, "A worker's record is their own",
     ("worker", "workers", "falling behind", "team", "overloaded", "workload", "productivity",
      "rankings", "rank", "scores", "monitor", "monitoring", "personal time", "worker records", "aggregate"),
     ("The official distribution provides no individual productivity scores, rankings, output per person "
      "or personal time tracking in programs, files or reports.",
      "Each person keeps their own skills, training and offered hours locally and chooses what to submit.",
      "Planning receives workplace or council totals only.",
      "Combine or withhold small groups where individuals could be identified.")),
)

NO_MATCH = ("I couldn't find a relevant section in the Project Guide. Try privacy, worker feedback, "
            "class struggle, surplus value or imperialism. For general questions, use Ask locally.")


def normalized(text):
    return " ".join("labour" if word == "labor" else word for word in re.findall(r"\w+", text.casefold()))


# Everyday questions can share isolated words with the catalogue ("build a
# spreadsheet", "second monitor"). Require project context for these terms.
AMBIGUOUS = {
    "vendor", "cloud", "build", "dependency", "dependencies", "network", "online", "reporting",
    "ai", "decision", "decide", "authority", "appeal", "appeals", "team", "suggestion", "suggestions",
    "feedback", "participation", "bottleneck", "rank", "scores", "monitor", "monitoring", "aggregate",
    "worker", "workers", "personal time", "what is the state", "about the state", "in capital",
    "three sources", "change the world", "higher phase", "lower phase",
}


def references(question, *, automatic=False):
    words = " " + normalized(question) + " "

    def mentions(term):
        return f" {term} " in words

    project = any(mentions(term) for term in ("project", "crimson", "policy", "principles md"))
    authors = [name for name in ("marx", "engels", "lenin") if mentions(name)]

    def score(terms, contextual=False):
        return sum(len(term.split()) for term in terms if mentions(term)
                   and (not automatic or contextual or term not in AMBIGUOUS))

    # Look up a specific work or concept before considering broad project values.
    matches = []
    named = []
    for book in READINGS:
        if authors and not any(name in book.author.casefold() for name in authors):
            continue
        weight = score(book.topics, bool(authors))
        if mentions(normalized(book.title)):
            named.append(book)
        if weight:
            matches.append((weight, book))
    matches.sort(key=lambda pair: pair[0], reverse=True)
    readings = named[:2] or [book for _, book in matches[:2]]

    ranked = [(score(row[2], project), row) for row in SECTIONS]
    ranked.sort(key=lambda pair: pair[0], reverse=True)
    policies = [row for weight, row in ranked if weight]
    if readings:
        # Words like "workers" alone shouldn't turn a history question into a policy claim.
        if policies and (project or mentions("our")):
            return [policies[0], readings[0]]
        return readings
    if policies:
        return policies[:2]
    if any(mentions(term) for term in ("your values", "project values", "project principles")):
        return [row for row in SECTIONS if row[0] in (4, 9, 12)]
    return []


def prepare(rows):
    material, sources = [], []
    for row in rows:
        if isinstance(row, Reading):
            material.append(f"Historical reading note (paraphrase): {row.citation}\n{row.note}")
            sources.append(f"Reading note — {row.citation}\nMarxists Internet Archive: {row.url}")
        else:
            number, title, _, passages = row
            label = f"PRINCIPLES.md §{number}: {title}"
            material.append(label + "\n" + "\n".join(passages))
            sources.append(label)
    return SYSTEM + "\n\n" + "\n\n".join(material), "Sources: " + "\n".join(sources)
