# SPDX-License-Identifier: GPL-3.0-or-later
"""A small, auditable selection of public Crimson Banner project policy."""
import re

SYSTEM = (
    "You are Crimson Banner OS's Project Guide. Answer briefly in plain language, using only the "
    "project excerpts below for claims about policy. Distinguish adopted policy, open questions, and "
    "any practical suggestion you make. Do not present a suggestion as a decision. If the excerpts "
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
      "collect data", "reporting", "network", "online"),
     ("No telemetry, analytics or automatic crash reports leave the machine.",
      "No external account or cloud service is required for ordinary local use.",
      "Enabling a service never authorises unrelated collection.",
      "Let users inspect diagnostic reports and decide whether to share them.")),
    (8, "Who decides, and who holds the keys",
     ("who decides", "authority", "governance", "succession", "appeal", "appeals",
      "maintainer", "ai", "decision", "decide"),
     ("The threshold, electorate, majority, appointment and recall of the head, appeals, emergency powers and "
      "succession procedure remain open for Party determination.",
      "AI tools may propose work but have no decision or signing authority.")),
    (9, "The mass line: suggestions are always welcome",
     ("mass line", "feedback", "suggestion", "suggestions", "falling behind", "team",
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

NO_MATCH = ("I couldn't find a relevant section in the Project Guide. Try asking about offline use, privacy, "
            "who decides, worker feedback or worker records. For general questions, use Ask locally.")


def references(question):
    words = " " + " ".join(re.findall(r"\w+", question.casefold())) + " "
    if any(f" {topic} " in words for topic in ("your values", "project values", "project principles",
                                                "marxism leninism", "marxist leninist")):
        return [row for row in SECTIONS if row[0] in (4, 9, 12)]

    def score(row):
        return sum(len(term.split()) for term in row[2] if f" {term} " in words)

    return [row for row in sorted(SECTIONS, key=score, reverse=True) if score(row)][:2]


def prepare(rows):
    excerpts = "\n\n".join(f"PRINCIPLES.md §{number}: {title}\n" + "\n".join(passages)
                           for number, title, _, passages in rows)
    note = "Sources: PRINCIPLES.md " + "; ".join(f"§{number} {title}" for number, title, _, _ in rows)
    return SYSTEM + "\n\nProject excerpts:\n" + excerpts, note
