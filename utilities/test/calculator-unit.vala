// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

Calc keys (string seq, bool precedence = false) {
    var c = new Calc ();
    c.precedence = precedence;
    foreach (var k in seq.split (" ")) {
        switch (k) {
        case "C": c.clear_all (); break;
        case "CE": c.clear_entry (); break;
        case "<": c.backspace (); break;
        case "=": c.equals (); break;
        case "(": c.open_bracket (); break;
        case ")": c.close_bracket (); break;
        case "±": c.negate (); break;
        case "%": c.percent (); break;
        case "E": c.exponent (); break;
        case "pi": case "e": c.constant (k); break;
        case "+": case "-": case "*": case "/": case "^": case "root": case "mod":
        case "and": case "or": case "xor": case "lsh": case "rsh": c.apply_op (k); break;
        default:
            if (k.get_char (0).isalpha () || k.has_prefix ("si:")) c.unary (k);
            else foreach (var ch in k.to_utf8 ()) c.digit (ch.to_string ());
            break;
        }
    }
    return c;
}

Calc sci (string seq) { return keys (seq, true); }

bool near (double got, double want, double within) { return (got - want).abs () <= within; }

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/calculator", () => {
        eq (keys ("12 + 30 =").display, "42", "12 + 30");
        eq (keys ("2 + 3 + 4 =").display, "9", "chained");
        var chain = keys ("2 + 3 *");
        yes (chain.display == "5" && chain.pending == "2 + 3 ×", "the sum so far, worked out as the next operator comes");
        eq (keys ("2 + 3 * 4 =").display, "20", "Standard works left to right, as a desk calculator");
        eq (keys ("7 / 2 =").display, "3.5", "a point, whatever the locale");
        eq (keys ("1 / 0 =").display, "Error", "dividing by nothing");
        eq (keys ("1 / 0 = 5").display, "5", "a digit after an error starts again");
        eq (keys ("0.1 + 0.2 =").display, "0.3", "fifteen figures, as .NET's G15");
        eq (keys ("1.2.3").display, "1.23", "one point");
        eq (keys (".5").display, "0.5", "a point first");
        eq (keys ("123 <").display, "12", "backspace");
        eq (keys ("5 <").display, "0", "backspace to nothing");
        eq (keys ("9 + 8 CE 1 =").display, "10", "CE clears only this number");
        var c = keys ("9 + 8 C");
        yes (c.display == "0" && c.pending == "", "C clears everything");
        eq (Calc.format (1e20), "1E+20", "large numbers");
        eq (Calc.format (-0.25), "-0.25", "negative");
        eq (keys ("5 + *").pending, "5 ×", "a second operator replaces the first");
        eq (keys ("5 + 3 = * 2 =").display, "16", "going on from a result");
        eq (keys ("5 + 3 = 2").display, "2", "a digit after Equals starts again");
        eq (keys ("5 + 3 =").pending, "5 + 3 =", "the finished calculation stays above the result");
        eq (keys ("5 ± ± ±").display, "-5", "± while typing");
        eq (keys ("200 + 10 % =").display, "220", "a percentage of what came before");
        eq (keys ("50 * 10 % =").display, "5", "a hundredth when multiplying");
        eq (keys ("9 sqrt + 1 =").pending, "√(9) + 1 =", "a function, as written");
        eq (keys ("4 recip").display, "0.25", "1/x");
        eq (keys ("0 recip").display, "Error", "1/0");
    });

    Test.add_func ("/calculator/scientific", () => {
        eq (sci ("2 + 3 * 4 =").display, "14", "multiplying first");
        eq (sci ("2 * 3 + 4 =").display, "10", "left to right at the same rank");
        eq (sci ("2 ^ 3 ^ 2 =").display, "512", "powers from the right");
        eq (sci ("2 + 3 * 4 ^ 2 =").display, "50", "powers before multiplying");
        eq (sci ("( 2 + 3 ) * 4 =").display, "20", "brackets");
        eq (sci ("( 2 + 3 ) * 4 =").pending, "(2 + 3) × 4 =", "brackets, as written");
        eq (sci ("2 * ( 3 + ( 4 - 1 ) ) =").display, "12", "brackets inside brackets");
        eq (sci ("2 * ( 3 + 4").pending, "2 × (3 +", "an open bracket, as written");
        eq (sci ("2 * ( 3 + 4 =").display, "14", "Equals closes what's open");
        var open = sci ("( ( 1");
        eq (open.open_brackets.to_string (), "2", "brackets counted");
        eq (sci ("30 sin").display, "0.5", "sin in degrees");
        eq (sci ("180 sin").display, "0", "sin 180° is nought, not 1.2E-16");
        eq (sci ("90 tan").display, "Error", "tan 90° has no value");
        eq (sci ("1 atan").display, "45", "inverse tangent in degrees");
        var rad = new Calc ();
        rad.angle = Angle.RADIANS;
        rad.constant ("pi"); rad.unary ("cos");
        eq (rad.display, "-1", "radians");
        var grad = new Calc ();
        grad.angle = Angle.GRADIANS;
        grad.digit ("1"); grad.digit ("0"); grad.digit ("0"); grad.unary ("sin");
        eq (grad.display, "1", "gradians");
        eq (sci ("5 fact").display, "120", "factorial");
        eq (sci ("2.5 fact").display, "Error", "factorial of whole numbers only");
        eq (sci ("100 log").display, "2", "log");
        eq (sci ("1 exp ln").display, "1", "e^x and ln");
        eq (sci ("27 cbrt").display, "3", "cube root");
        eq (sci ("8 root 3 =").display, "2", "y-th root");
        eq (sci ("8 ± root 3 =").display, "-2", "odd roots of negatives");
        eq (sci ("17 mod 5 =").display, "2", "mod");
        eq (sci ("-1 sqrt").display, "Error", "no real square root");
        eq (sci ("1.5 E 3").display, "1.5E+3", "exponent typed");
        eq (sci ("1.5 E 3 ± + 1 =").display, "1.0015", "a negative exponent");
        eq (sci ("pi * 2 =").pending, "π × 2 =", "π, as written");
        eq (sci ("2 sqr sqr").pending, "sqr(sqr(2))", "functions of functions");
        eq (sci ("3 + 4 sqr =").display, "19", "a function binds tightest");
    });

    Test.add_func ("/calculator/engineering", () => {
        eq (Calc.format_eng (4700), "4.7E+03", "engineering notation");
        eq (Calc.format_eng (0.000022), "22E-06", "small numbers");
        eq (Calc.format_eng (-123456), "-123.456E+03", "negative");
        eq (Calc.format_eng (999.9999999999999), "1E+03", "rounded up to the next thousand");
        eq (Calc.format_eng (12), "12", "no exponent below a thousand");
        eq (Calc.format_si (4700), "4.7 k", "kilo");
        eq (Calc.format_si (2.2e-7), "220 n", "nano");
        eq (Calc.format_si (1e15), "1E+15", "beyond tera");
        eq (sci ("4.7 si:k").display, "4700", "an SI prefix multiplies");
        eq (sci ("4.7 si:k * 2 =").pending, "4.7k × 2 =", "and reads as written");
        eq (sci ("10 si:µ").display, "1E-05", "micro");
        eq (Calc.in_base (255, 16), "FF", "hex");
        eq (Calc.in_base (8, 8), "10", "octal");
        eq (Calc.in_base (5, 2), "0101", "binary in fours");
        eq (Calc.in_base (-1, 16), "FFFFFFFFFFFFFFFF", "two's complement");
        eq (Calc.in_base (12.9, 10), "12", "the whole part");
        yes (Calc.in_base (1e30, 16) == null, "too big for 64 bits");
        eq (sci ("12 and 10 =").display, "8", "AND");
        eq (sci ("12 or 3 =").display, "15", "OR");
        eq (sci ("12 xor 10 =").display, "6", "XOR");
        eq (sci ("0 not").display, "-1", "NOT");
        eq (sci ("1 lsh 4 =").display, "16", "shift left");
        eq (sci ("256 rsh 4 =").display, "16", "shift right");
        eq (sci ("1 or 2 and 3 =").display, "3", "AND before OR");
        eq (sci ("1 + 1 lsh 2 =").display, "8", "adding before shifting");
        var e = new Calc ();
        e.engineering = true;
        e.digit ("4"); e.digit ("7"); e.digit ("0"); e.digit ("0");
        eq (e.display, "4700", "typed as typed");
        e.equals ();
        eq (e.display, "4.7E+03", "the result in engineering notation");
    });

    Test.add_func ("/calculator/history", () => {
        string dir;
        try { dir = DirUtils.make_tmp ("calc-test-XXXXXX"); } catch (Error e) { error (e.message); }
        var path = Path.build_filename (dir, "calculator.json");
        var s = new CalcStore (path);
        s.load ();
        yes (s.entries.length == 0 && s.mode == CalcMode.STANDARD, "nothing yet");
        var c = new Calc ();
        c.calculated.connect ((x, r) => s.add (x, r));
        c.digit ("2"); c.apply_op ("+"); c.digit ("3"); c.equals ();
        c.digit ("5"); c.equals ();
        c.digit ("9"); c.unary ("sqrt"); c.equals ();
        eq (s.entries.length.to_string (), "2", "a plain number is no calculation");
        eq (s.entries[0].expression, "√(9)", "newest first");
        eq (s.entries[1].result, "5", "its result");
        s.mode = CalcMode.ENGINEERING;
        s.angle = Angle.GRADIANS;
        s.try_save ();
        var again = new CalcStore (path);
        again.load ();
        yes (again.entries.length == 2 && again.entries[1].expression == "2 + 3", "read back");
        yes (again.mode == CalcMode.ENGINEERING && again.angle == Angle.GRADIANS, "the mode and angle kept");
        for (int i = 0; i < CalcStore.LIMIT + 5; i++) again.add ("%d + 1".printf (i), (i + 1).to_string ());
        eq (again.entries.length.to_string (), CalcStore.LIMIT.to_string (), "at most a hundred");
        again.clear ();
        var cleared = new CalcStore (path);
        cleared.load ();
        yes (cleared.entries.length == 0 && cleared.mode == CalcMode.ENGINEERING, "cleared, the mode kept");
        try {
            FileUtils.set_contents (path, "{ \"mode\": 7, \"history\": [ 1, { \"expression\": \"1 + 1\" }, { \"expression\": \"2 × 2\", \"result\": \"4\" } ] }");
        } catch (Error e) { error (e.message); }
        var odd = new CalcStore (path);
        odd.load ();
        yes (odd.mode == CalcMode.STANDARD && odd.entries.length == 1 && odd.entries[0].result == "4", "a strange file read as far as it makes sense");
        try { FileUtils.set_contents (path, "not json {"); } catch (Error e) { error (e.message); }
        var broken = new CalcStore (path);
        broken.load ();
        yes (broken.entries.length == 0, "a damaged file starts empty");
        var nowhere = new CalcStore (Path.build_filename (dir, "missing", "calculator.json"));
        Test.expect_message (null, LogLevelFlags.LEVEL_WARNING, "*Calculator history not saved*");
        nowhere.add ("1 + 1", "2");
        Test.assert_expected_messages ();
        yes (nowhere.entries.length == 1, "a failed write keeps the history in memory");
        FileUtils.remove (path);
        DirUtils.remove (dir);
    });

    Test.add_func ("/calculator/financial", () => {
        // as a spreadsheet's PMT, FV, NPER and RATE work them out
        var loan = new Tvm ();
        loan.n = 360; loan.rate = 5; loan.pv = 200000; loan.fv = 0;
        yes (near (loan.solve (TvmField.PMT), -1073.64, 0.005), "a mortgage's monthly payment");
        eq (Tvm.figure (TvmField.PMT, loan.pmt), "-1073.64", "to the cent");
        yes (near (loan.total_interest (), 186511.57, 0.05), "the interest over the loan");
        yes (near (loan.solve (TvmField.PV), 200000, 1e-6), "and back to what was borrowed");
        var save = new Tvm ();
        save.n = 10; save.rate = 6; save.pv = -500; save.pmt = -200; save.at_start = true;
        yes (near (save.solve (TvmField.FV), 2581.40, 0.005), "savings paid at the start of each month");
        var nper = new Tvm ();
        nper.rate = 12; nper.pmt = -100; nper.pv = -1000; nper.fv = 10000; nper.at_start = true;
        yes (near (nper.solve (TvmField.N), 59.6738, 0.0001), "how many payments");
        var rate = new Tvm ();
        rate.n = 48; rate.pmt = -200; rate.pv = 8000;
        yes (near (rate.solve (TvmField.RATE), 9.2418, 0.0005), "the yearly rate");
        var flat = new Tvm ();
        flat.n = 10; flat.rate = 0; flat.pv = 1000;
        yes (near (flat.solve (TvmField.PMT), -100, 1e-9), "no interest");
        var none = new Tvm ();
        none.n = 10; none.pv = 1000; none.pmt = 100; none.fv = 1000;
        yes (none.solve (TvmField.RATE).is_nan (), "no rate makes paying in and getting back agree");
        var yearly = new Tvm ();
        yearly.per_year = 1; yearly.n = 2; yearly.rate = 10; yearly.pv = -100;
        yes (near (yearly.solve (TvmField.FV), 121, 1e-9), "yearly compounding");
        eq (CalcMode.from_id ("financial").title (), "Financial", "modes by name");
        eq (CalcMode.from_id ("nonsense").id (), "standard", "Standard otherwise");
    });

    return Test.run ();
}
