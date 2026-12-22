// SPDX-License-Identifier: GPL-3.0-or-later
// Questions from a spreadsheet (README.md, "Questions from a spreadsheet"): a CSV file whose first line names its columns.
//   question, answer, wrong…, source, kind
// Commas, semicolons and tabs all part the columns, as spreadsheets in different countries save them. A line that can't
// be read is listed with its number and left out, never guessed at.
namespace Quizzes {

public class Imported : Object {
    public GenericArray<Question> questions = new GenericArray<Question> ();
    public GenericArray<string> problems = new GenericArray<string> ();
}

/// A line of the table, and where it starts in the file (a quoted cell can hold line breaks).
public class TableRow : Object {
    public int line;
    public GenericArray<string> cells = new GenericArray<string> ();
}

namespace Spreadsheet {
    public GenericArray<TableRow> rows (string text, char mark) {
        var list = new GenericArray<TableRow> ();
        var row = new TableRow ();
        row.line = 1;
        var cell = new StringBuilder ();
        bool quoted = false;
        int line = 1;
        for (int i = 0; i < text.length; i++) {
            char c = text[i];
            if (c == '\n') line++;
            if (quoted) {
                if (c == '"' && text[i + 1] == '"') { cell.append_c ('"'); i++; }
                else if (c == '"') quoted = false;
                else cell.append_c (c);
            } else if (c == '"' && cell.str.strip () == "") {
                cell.truncate ();
                quoted = true;
            } else if (c == mark) {
                row.cells.add (cell.str.strip ());
                cell.truncate ();
            } else if (c == '\n') {
                row.cells.add (cell.str.strip ());
                cell.truncate ();
                list.add (row);
                row = new TableRow ();
                row.line = line;
            } else {
                cell.append_c (c);
            }
        }
        row.cells.add (cell.str.strip ());
        list.add (row);
        var filled = new GenericArray<TableRow> ();
        for (int i = 0; i < list.length; i++)
            for (int k = 0; k < list[i].cells.length; k++)
                if (list[i].cells[k] != "") { filled.add (list[i]); break; }
        return filled;
    }

    /// What parts the columns: whichever comes most in the first line, outside quotes.
    public char separator (string text) {
        int commas = 0, semicolons = 0, tabs = 0;
        bool quoted = false;
        for (int i = 0; i < text.length && (quoted || text[i] != '\n'); i++) {
            if (text[i] == '"') quoted = !quoted;
            else if (!quoted && text[i] == ',') commas++;
            else if (!quoted && text[i] == ';') semicolons++;
            else if (!quoted && text[i] == '\t') tabs++;
        }
        if (tabs > commas && tabs >= semicolons) return '\t';
        return semicolons > commas ? ';' : ',';
    }

    public Imported read (string data) {
        var res = new Imported ();
        if (!data.validate ()) { res.problems.add ("The file isn't UTF-8 text. Save it from the spreadsheet as CSV, UTF-8."); return res; }
        var text = data.has_prefix ("\xEF\xBB\xBF") ? data.substring (3) : data;
        text = text.replace ("\r\n", "\n").replace ("\r", "\n");
        var table = rows (text, separator (text));
        if (table.length == 0) { res.problems.add ("The file is empty."); return res; }

        int c_question = -1, c_answer = -1, c_source = -1, c_kind = -1;
        int[] wrong = {};
        for (int i = 0; i < table[0].cells.length; i++) {
            var name = table[0].cells[i].down ();
            if (name == "question") c_question = i;
            else if (name == "answer") c_answer = i;
            else if (name == "source") c_source = i;
            else if (name == "kind") c_kind = i;
            else if (name.has_prefix ("wrong")) wrong += i;
        }
        if (c_question < 0 || c_answer < 0) {
            res.problems.add ("The first line has to name the columns, with at least \"question\" and \"answer\".");
            return res;
        }
        for (int r = 1; r < table.length; r++) {
            var row = table[r];
            var q = new Question ();
            q.prompt = cell (row, c_question);
            q.source = cell (row, c_source);
            var answer = cell (row, c_answer);
            string[] others = {};
            foreach (int c in wrong) if (cell (row, c) != "") others += cell (row, c);
            var said = cell (row, c_kind).down ();
            Kind kind = others.length > 0 ? Kind.CHOICE : Kind.SHORT;
            if (said != "" && !Kind.parse (said, out kind)) {
                res.problems.add ("Line %d: the kind has to be choice, short or discussion, not \"%s\".".printf (row.line, said));
                continue;
            }
            if (others.length > 0 && kind != Kind.CHOICE) {
                res.problems.add ("Line %d: only a choice question can have wrong answers.".printf (row.line));
                continue;
            }
            if (others.length >= Question.MAX_CHOICES) {
                res.problems.add ("Line %d: a question can have %d choices at most.".printf (row.line, Question.MAX_CHOICES));
                continue;
            }
            q.kind = kind;
            if (kind == Kind.CHOICE) {
                foreach (var o in others) q.choices.add (o);
                if (answer != "") {
                    // the table always gives the right answer first; put it somewhere that doesn't give it away, and the
                    // same place each time the file is read
                    q.right = (int) (q.prompt.hash () % (uint) (others.length + 1));
                    q.choices.insert (q.right, answer);
                }
            } else {
                q.answer = answer;
            }
            var missing = q.missing ();
            if (missing != null) { res.problems.add ("Line %d: %s.".printf (row.line, lacks (q))); continue; }
            res.questions.add (q);
        }
        if (res.questions.length == 0 && res.problems.length == 0) res.problems.add ("There are no questions under the first line.");
        return res;
    }

    private string lacks (Question q) {
        if (q.prompt == "") return "there's no question";
        if (q.kind == Kind.CHOICE && q.right >= 0) return "a choice question needs a wrong answer too";
        return "there's no answer";
    }

    private string cell (TableRow row, int c) {
        return c >= 0 && c < row.cells.length ? row.cells[c] : "";
    }
}

}
