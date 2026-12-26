// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;
namespace Utility {
delegate void SheetsAction ();
delegate void FormatAction (SheetFormat f);
delegate void SheetColourAction(uint colour);
// Compact swatch controls match the native Writer and Slides office palette.
private class SheetsColour : Gtk.Box {
    private Gtk.MenuButton control=new Gtk.MenuButton();
    private Gtk.Box line=new Gtk.Box(Gtk.Orientation.HORIZONTAL,0);
    private Gtk.CssProvider line_style=new Gtk.CssProvider();
    public signal void picked(uint colour);
    public SheetsColour(string? icon,string? label,string tip,string clear){
        control.add_css_class("flat");control.add_css_class("tool");control.add_css_class("sheets-colour");
        control.always_show_arrow=false;control.tooltip_text=tip;
        control.update_property(Gtk.AccessibleProperty.LABEL,tip,-1);
        var face=new Gtk.Box(Gtk.Orientation.VERTICAL,1);
        face.valign=Gtk.Align.CENTER;face.halign=Gtk.Align.CENTER;
        if(label!=null)face.append(new Gtk.Label(label));else if(icon!=null)face.append(new Gtk.Image.from_icon_name(icon));
        line.add_css_class("office-colour-line");line.get_style_context().add_provider(line_style,Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION+3);
        face.append(line);control.child=face;append(control);
        var pop=new Gtk.Popover();pop.has_arrow=false;
        pop.child=palette(clear,value=>{pop.popdown();picked(value);});
        control.popover=pop;set_colour(0);
    }
    public void set_colour(uint value){
        line_style.load_from_string(value==0?"* { background: transparent; border: 1px solid @border; }":"* { background: #%06X; border: none; }".printf(value&0xffffffU));
    }
    public static Gtk.Box palette(string clear,owned SheetColourAction cb){
        var box=new Gtk.Box(Gtk.Orientation.VERTICAL,6);
        box.margin_start=6;box.margin_end=6;box.margin_top=6;box.margin_bottom=6;
        var grid=new Gtk.Grid();grid.column_spacing=4;grid.row_spacing=4;
        string[] colours={"#000000","#404040","#7F7F7F","#BFBFBF","#FFFFFF","#C8102E","#E8590C","#F2C200","#2F9E44","#0B7285","#1C7ED6","#5F3DC4","#A61E4D","#8B4513","#FFD8A8","#FFF3BF","#D3F9D8","#C5F6FA","#D0EBFF","#E5DBFF"};
        for(int i=0;i<colours.length;i++){
            string colour=colours[i];uint value=0;SheetDisplay.parse_hex(colour,out value);
            var swatch=new Gtk.Button();swatch.add_css_class("office-swatch");swatch.tooltip_text=colour;
            swatch.update_property(Gtk.AccessibleProperty.LABEL,colour,-1);
            var css=new Gtk.CssProvider();css.load_from_string("* { background-color: %s; background-image: none; }".printf(colour));
            // over the glass's own sheet, which draws a menu's buttons
            swatch.get_style_context().add_provider(css,Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION+11);
            swatch.clicked.connect(()=>cb(value));grid.attach(swatch,i%5,i/5);
        }
        box.append(grid);
        var reset=new Gtk.Button.with_label(clear);reset.add_css_class("flat");reset.clicked.connect(()=>cb(0));box.append(reset);
        var row=new Gtk.Box(Gtk.Orientation.HORIZONTAL,4);
        var custom=new Gtk.Entry();custom.placeholder_text="#RRGGBB";custom.width_chars=9;custom.max_length=7;
        custom.tooltip_text="Custom hexadecimal colour";
        var apply=new Gtk.Button.with_label("Apply");apply.add_css_class("flat");
        var error=new Gtk.Label("Enter a six-digit hexadecimal colour.");error.add_css_class("error");error.visible=false;error.wrap=true;
        apply.clicked.connect(()=>{uint value=0;if(SheetDisplay.parse_hex(custom.text,out value)){error.visible=false;cb(value);}else error.visible=true;});
        custom.activate.connect(()=>apply.activate());custom.changed.connect(()=>error.visible=false);
        row.append(custom);row.append(apply);box.append(row);box.append(error);return box;
    }
}
private class SheetsTab : Object {
    public SheetDocument document = new SheetDocument ();
    public string? path;
    public bool dirty;
    public int row;
    public int column;
    public int anchor_row;
    public int anchor_col;
    public double scroll_x;
    public double scroll_y;
    public double zoom = 1;
    public Gtk.Label? label;
    public bool filter_open;
    public uint filter_col;
    public uint filter_op;
    public string filter_value="";
}
class SheetsWindow : Gtk.ApplicationWindow, Opener, ManyOpener {
    private GenericArray<SheetsTab> documents = new GenericArray<SheetsTab> ();
    private Gtk.Box tab_strip = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
    private int active_tab;
    private bool tab_busy;
    private GenericArray<string> pending_paths=new GenericArray<string>();
    private ulong doc_handler;
    private SheetDocument doc = new SheetDocument ();
    private string? path;
    private SheetsGrid grid;
    private Gtk.Overlay host = new Gtk.Overlay ();
    private Gtk.Entry editor = new Gtk.Entry ();
    private Gtk.Entry formula_entry = new Gtk.Entry ();
    private Gtk.Label address = new Gtk.Label ("A1");
    private Gtk.Label status = new Gtk.Label ("Ready");
    private Gtk.Label name_label = new Gtk.Label ("Untitled");
    private Gtk.Label zoom_label = new Gtk.Label ("100%");
    private Gtk.Label state_label = new Gtk.Label ("");
    private Gtk.Box tab_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.DropDown num_format = choice ({"General","Number","Thousands","Currency","Percent","Date","Text"},124);
    private Gtk.ToggleButton bold = new Gtk.ToggleButton.with_label ("B");
    private Gtk.ToggleButton italic = new Gtk.ToggleButton.with_label ("I");
    private Gtk.ToggleButton underline = new Gtk.ToggleButton.with_label ("U");
    private bool syncing;
    private bool editing;
    private bool formula_pending;
    private int formula_r;
    private int formula_c;
    private bool dirty;
    private bool closing;
    private int edit_r;
    private int edit_c;
    private SheetBlock? clipboard_block;
    private Gdk.ContentProvider? clipboard_provider;
    private bool clipboard_cut;
    private SheetsColour text_colour;
    private SheetsColour fill_colour;
    private Gtk.Popover? colour_popup;
    private Gtk.Box filter_panel=new Gtk.Box(Gtk.Orientation.HORIZONTAL,8);
    private Gtk.ScrolledWindow filter_scroll=new Gtk.ScrolledWindow();
    private Gtk.DropDown filter_col=choice({"A"},170);
    private Gtk.DropDown filter_op=choice({"contains","equals","not equal",">","<","blank","not blank"},120);
    private Gtk.Entry filter_value=new Gtk.Entry();
    private Gtk.Button freeze_button;
    private Gtk.Button filter_button;
    private string[] filter_ops={"contains","equals","not equal",">","<","blank","not blank"};
    public SheetsWindow (Gtk.Application app,bool sample) {
        Object (application:app,title:"Untitled - Sheets");
        set_default_size (1180,720); set_size_request (780,460);
        Crimson.glass_window (this);
        Office.install_css();
        var css = new Gtk.CssProvider ();
        css.load_from_string ("""
            .sheets-colour arrow, .sheets-border arrow { -gtk-icon-size: 0; min-width: 0; margin: 0; }
            .sheets-formula { padding: 5px 14px; }
            .sheets-formula entry { min-height: 30px; border-radius: 7px; }
            .sheets-name { min-height: 28px; padding: 0 8px; border: 1px solid @rule; border-radius: 7px; font-weight: 600; font-feature-settings: "tnum"; }
            .sheets-fx { font-style: italic; margin: 0 2px; }
            .sheets-editor { border: 2px solid @accent; border-radius: 0; min-height: 0; padding: 0 3px; }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (),css,Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION+3);
        grid = new SheetsGrid (doc);
        var root = new Gtk.Box (Gtk.Orientation.VERTICAL,0);
        // Open spreadsheets, shown only once there are two or more; the header names the one in front.
        tab_bar.add_css_class ("office-tabs"); Crimson.on_glass (tab_bar);
        var tab_scroll = new Gtk.ScrolledWindow ();
        tab_scroll.hscrollbar_policy = Gtk.PolicyType.AUTOMATIC; tab_scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        tab_scroll.propagate_natural_height = true; tab_scroll.hexpand = true; tab_scroll.child = tab_strip; tab_bar.append (tab_scroll);
        root.append(tab_bar);
        // Everything done with the whole spreadsheet lives in ⋯, as in Writer; the cell's tools are in the row below.
        var menu = new GLib.Menu ();
        var file = new GLib.Menu (); var edit = new GLib.Menu (); var fmt = new GLib.Menu (); var data = new GLib.Menu (); var insert = new GLib.Menu (); var help = new GLib.Menu (); var shut = new GLib.Menu ();
        action(file,"New spreadsheet","new","document-new-symbolic",()=>new_sheet());
        action(file,"Open…","open","document-open-symbolic",()=>choose_open.begin());
        action(file,"Save","save","document-save-symbolic",()=>save_active.begin(false));
        action(file,"Save as…","save-as","document-save-as-symbolic",()=>save_active.begin(true));
        action(shut,"Close spreadsheet","close","window-close-symbolic",()=>close_tab.begin(active_tab));
        app.set_accels_for_action("win.open",{"<Control>o"});
        app.set_accels_for_action("win.save",{"<Control>s"});
        app.set_accels_for_action("win.save-as",{"<Control><Shift>s"});
        app.set_accels_for_action ("win.new", {"<Control>n"});
        action(edit,"Undo","undo","edit-undo-symbolic",()=>doc.undo());
        action(edit,"Redo","redo","edit-redo-symbolic",()=>doc.redo());
        action(edit,"Cut","cut","edit-cut-symbolic",()=>copy(true));
        action(edit,"Copy","copy","edit-copy-symbolic",()=>copy(false));
        action(edit,"Paste","paste","edit-paste-symbolic",()=>paste.begin());
        action(edit,"Clear contents","clear","edit-clear-symbolic",()=>clear_cells());
        action(edit,"Fill down","fill-down","go-down-symbolic",()=>fill_selection(true));
        action(edit,"Fill right","fill-right","go-next-symbolic",()=>fill_selection(false));
        action(edit,"Select all","select-all","edit-select-all-symbolic",()=>grid.select_all());
        action(fmt,"Bold","bold","format-text-bold-symbolic",()=>toggle_format("bold"));
        action(fmt,"Italic","italic","format-text-italic-symbolic",()=>toggle_format("italic"));
        action(fmt,"Underline","underline","format-text-underline-symbolic",()=>toggle_format("underline"));
        action(fmt,"Text colour…","text-colour","format-text-color-symbolic",()=>show_colour_palette(false));
        action(fmt,"Fill colour…","fill-colour","color-select-symbolic",()=>show_colour_palette(true));
        var align_menu=new GLib.Menu();
        action(align_menu,"Automatic","align-auto","",()=>apply_format(f=>f.align=0));
        action(align_menu,"Left","align-left","format-justify-left-symbolic",()=>apply_format(f=>f.align=1));
        action(align_menu,"Centre","align-centre","format-justify-center-symbolic",()=>apply_format(f=>f.align=2));
        action(align_menu,"Right","align-right","format-justify-right-symbolic",()=>apply_format(f=>f.align=3));
        fmt.append_submenu("Alignment",align_menu);
        var border_menu=new GLib.Menu();
        string[] border_modes={"all","outline","left","top","right","bottom","none"};
        string[] border_labels={"All borders","Outline borders","Left border","Top border","Right border","Bottom border","No borders"};
        for(int i=0;i<border_modes.length;i++){
            string mode=border_modes[i];action(border_menu,border_labels[i],"borders-"+mode,"",()=>apply_borders(mode));
        }
        fmt.append_submenu("Borders",border_menu);
        action(fmt,"More decimals","decimals-more","",()=>decimals(1));
        action(fmt,"Fewer decimals","decimals-fewer","",()=>decimals(-1));
        action(fmt,"Auto-fit column","auto-fit","zoom-fit-best-symbolic",()=>{doc.begin_edit();for(int c=grid.first_col;c<=grid.last_col;c++)grid.auto_fit(c);doc.end_edit();});
        action(fmt,"Reset sizes","reset-sizes","edit-clear-symbolic",()=>doc.reset_sizes());
        action(fmt,"Clear formatting","clear-format","edit-clear-symbolic",()=>apply_format(f=>{f.bold=false;f.italic=false;f.underline=false;f.color=0;f.fill=0;f.align=0;f.borders=0;f.number_format=SheetNumberFormat.GENERAL;f.decimals=-1;}));
        var formats=new GLib.Menu (); fmt.append_submenu("Number format",formats);
        string[] names={"General","Number","Thousands","Currency","Percent","Date","Text"};
        for(int i=0;i<names.length;i++){ int n=i; action(formats,names[i],"num-"+i.to_string(),"",()=>apply_format(f=>f.number_format=(SheetNumberFormat)n)); }
        action(data,"Sort A to Z","sort-asc","view-sort-ascending-symbolic",()=>sort_selected(true));
        action(data,"Sort Z to A","sort-desc","view-sort-descending-symbolic",()=>sort_selected(false));
        action(data,"Filter…","filter","view-filter-symbolic",()=>show_filter());
        action(data,"Show all rows","clear-filter","",()=>clear_filter());
        var panes=new GLib.Menu();
        action(panes,"Freeze top row","freeze-row","",()=>freeze("row"));
        action(panes,"Freeze first column","freeze-col","",()=>freeze("col"));
        action(panes,"Freeze panes at selection","freeze-selection","view-pin-symbolic",()=>freeze("selection"));
        action(panes,"Unfreeze panes","unfreeze","",()=>freeze("none"));
        data.append_section(null,panes);
        action(insert,"Chart from selection…","chart","office-chart-bar-symbolic",()=>make_chart());
        action(help,"About Sheets","about","help-about-symbolic",()=>Crimson.tell.begin(this,"Sheets","Create spreadsheets with formulas, formatting, sorting, filters, frozen panes and charts. Open and save XLSX, CSV and TSV files, and open ODS files. XLSX support is limited to one worksheet per workbook."));
        var parts=new GLib.Menu(); parts.append_submenu("Edit",edit); parts.append_submenu("Format",fmt); parts.append_submenu("Data",data); parts.append_submenu("Insert",insert);
        menu.append_section(null,file); menu.append_section(null,parts); menu.append_section(null,help); menu.append_section(null,shut);
        var open_pill=Crimson.pill("Open");open_pill.tooltip_text="Open a spreadsheet (Ctrl+O)";open_pill.clicked.connect(()=>choose_open.begin());
        var save_pill=Crimson.pill("Save as…",true);save_pill.tooltip_text="Save with a name, in a format (Ctrl+Shift+S)";save_pill.clicked.connect(()=>save_active.begin(true));
        root.append(Office.header(name_label,state_label,new Gtk.Widget[]{open_pill,save_pill},menu,"New, save, edit, format, data, close"));
        // The work, on the sheet set into the window's glass.
        var work = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        root.append (Crimson.deck_sheet (work, "under-bar over-foot"));
        // One row of tools, as in Writer.
        var tools=Office.tools_row();
        tools.append(tool("edit-undo-symbolic","Undo (Ctrl+Z)",()=>doc.undo())); tools.append(tool("edit-redo-symbolic","Redo (Ctrl+Y)",()=>doc.redo())); tools.append(Office.sep());
        setup_toggle(bold,"Bold (Ctrl+B)","bold"); setup_toggle(italic,"Italic (Ctrl+I)","italic"); setup_toggle(underline,"Underline (Ctrl+U)","underline");
        Office.toggle_face(bold,"<b>B</b>",null,"Bold (Ctrl+B)");Office.toggle_face(italic,"<i>I</i>",null,"Italic (Ctrl+I)");Office.toggle_face(underline,"<u>U</u>",null,"Underline (Ctrl+U)");
        tools.append(bold); tools.append(italic); tools.append(underline);
        text_colour=new SheetsColour(null,"A","Text colour","Automatic colour");
        text_colour.picked.connect(value=>apply_format(f=>f.color=value));tools.append(text_colour);
        fill_colour=new SheetsColour("color-select-symbolic",null,"Fill colour","No fill");
        fill_colour.picked.connect(value=>apply_format(f=>f.fill=value));tools.append(fill_colour);
        var border_button=new Gtk.MenuButton();border_button.add_css_class("flat");border_button.add_css_class("tool");border_button.add_css_class("sheets-border");border_button.icon_name="view-grid-symbolic";
        border_button.always_show_arrow=false;border_button.tooltip_text="Borders";border_button.menu_model=border_menu;tools.append(border_button);
        tools.append(Office.sep());
        tools.append(tool("format-justify-left-symbolic","Align left",()=>apply_format(f=>f.align=1)));
        tools.append(tool("format-justify-center-symbolic","Centre",()=>apply_format(f=>f.align=2)));
        tools.append(tool("format-justify-right-symbolic","Align right",()=>apply_format(f=>f.align=3)));
        tools.append(Office.sep()); num_format.tooltip_text="Number format"; tools.append(num_format);
        num_format.notify["selected"].connect(()=>{if(!syncing && num_format.selected<7)apply_format(f=>f.number_format=(SheetNumberFormat)num_format.selected);});
        tools.append(text_tool("$","Currency",()=>apply_format(f=>f.number_format=SheetNumberFormat.CURRENCY)));
        tools.append(text_tool("%","Percent",()=>apply_format(f=>f.number_format=SheetNumberFormat.PERCENT)));
        tools.append(text_tool(".0−","Fewer decimals",()=>decimals(-1)));
        tools.append(text_tool(".0+","More decimals",()=>decimals(1)));
        tools.append(Office.sep());
        tools.append(tool("view-sort-ascending-symbolic","Sort A to Z by the selected column",()=>sort_selected(true)));
        tools.append(tool("view-sort-descending-symbolic","Sort Z to A by the selected column",()=>sort_selected(false)));
        filter_button=text_tool("Filter","Filter rows",()=>show_filter());tools.append(filter_button);
        freeze_button=tool("view-pin-symbolic","Freeze or unfreeze top row",()=>freeze("toggle"));tools.append(freeze_button);
        tools.append(Office.sep());
        tools.append(text_tool("Chart","Chart from selection",()=>make_chart()));
        var tool_scroll=new Gtk.ScrolledWindow(); tool_scroll.hscrollbar_policy=Gtk.PolicyType.EXTERNAL; tool_scroll.vscrollbar_policy=Gtk.PolicyType.NEVER; tool_scroll.propagate_natural_height=true; tool_scroll.child=tools; work.append(tool_scroll);
        // The cell's address and contents, as a strip under the tools.
        var bar=new Gtk.Box(Gtk.Orientation.HORIZONTAL,8); bar.add_css_class("office-strip"); bar.add_css_class("sheets-formula");
        address.width_request=80; address.add_css_class("sheets-name"); address.tooltip_text="The selected cell"; bar.append(address);
        var fx=new Gtk.Label("fx"); fx.add_css_class("dim-label"); fx.add_css_class("sheets-fx"); bar.append(fx);
        formula_entry.hexpand=true; formula_entry.placeholder_text="A value, or a formula starting with ="; bar.append(formula_entry); work.append(bar);
        filter_panel.add_css_class("office-strip");
        var fk=Office.kicker("FILTER"); fk.valign=Gtk.Align.CENTER; fk.margin_end=8; filter_panel.append(fk);
        filter_panel.append(Office.dim("Show rows where column"));
        filter_panel.append(filter_col);filter_panel.append(filter_op);
        filter_value.width_request=160;filter_value.width_chars=15;filter_panel.append(filter_value);
        var apply_filter_button=Crimson.pill("Apply");
        apply_filter_button.clicked.connect(apply_filter_now);filter_panel.append(apply_filter_button);
        var show_all=Crimson.pill("Show all");show_all.clicked.connect(clear_filter);filter_panel.append(show_all);
        filter_panel.append(Office.gap());
        filter_panel.append(Office.dim("The first row is kept as a heading"));
        filter_panel.append(tool("window-close-symbolic","Close the filter",()=>{filter_scroll.visible=false;grid.grab_focus();}));
        filter_scroll.hscrollbar_policy=Gtk.PolicyType.EXTERNAL;filter_scroll.vscrollbar_policy=Gtk.PolicyType.NEVER;
        filter_scroll.propagate_natural_height=true;filter_scroll.child=filter_panel;filter_scroll.visible=false;work.append(filter_scroll);
        filter_op.notify["selected"].connect(()=>filter_value.sensitive=filter_op.selected<5);
        filter_value.activate.connect(apply_filter_now);
        formula_entry.changed.connect(()=>{if(!syncing){if(!formula_pending){formula_r=grid.row;formula_c=grid.column;}formula_pending=true;}});
        formula_entry.activate.connect(()=>{commit_formula();grid.grab_focus();});
        var formula_focus=new Gtk.EventControllerFocus();formula_focus.leave.connect(()=>commit_formula());formula_entry.add_controller(formula_focus);
        grid.accessible_role = Gtk.AccessibleRole.GROUP;
        var navigation = new Gtk.EventControllerKey ();
        navigation.key_pressed.connect ((key, code, mods) => {
            if (key != Gdk.Key.F6) return false;
            if (grid.has_focus) return formula_entry.grab_focus ();
            return grid.grab_focus ();
        });
        ((Gtk.Widget) this).add_controller (navigation);
        host.child=grid; host.hexpand=true; host.vexpand=true;
        editor.halign=Gtk.Align.START; editor.valign=Gtk.Align.START; editor.add_css_class("sheets-editor"); editor.visible=false; host.add_overlay(editor);
        editor.activate.connect(()=>end_edit(true,1,0));
        var ek=new Gtk.EventControllerKey(); ek.key_pressed.connect((k,code,mods)=>{if(k==Gdk.Key.Escape){end_edit(false,0,0);return true;}if(k==Gdk.Key.Tab){end_edit(true,0,(mods&Gdk.ModifierType.SHIFT_MASK)!=0?-1:1);return true;}return false;}); editor.add_controller(ek);
        var focus=new Gtk.EventControllerFocus(); focus.leave.connect(()=>{if(editing)end_edit(true,0,0,false);}); editor.add_controller(focus);
        var body=new Gtk.Grid(); body.hexpand=true; body.vexpand=true;
        body.attach(host,0,0); body.attach(new Gtk.Scrollbar(Gtk.Orientation.VERTICAL,grid.vertical),1,0);
        body.attach(new Gtk.Scrollbar(Gtk.Orientation.HORIZONTAL,grid.horizontal),0,1); work.append(body);
        // The status line, with zoom as − % + like Writer's.
        var foot=Office.status_row(); status.xalign=0; status.add_css_class("caption"); status.add_css_class("dim-label"); foot.append(status);
        foot.append(Office.gap());
        Office.zoom_controls(foot,zoom_label,(d)=>set_zoom(grid.zoom+d*0.1));
        root.append(foot);
        child=root;
        grid.selection_changed.connect(sync_selection);
        grid.edit_requested.connect(begin_edit);
        grid.command.connect((name)=>{var a=lookup_action(name);if(a!=null)a.activate(null);});
        grid.context_requested.connect(show_context_menu);
        context_action("edit-cell",()=>begin_edit(null));
        context_action("chart-edit",()=>edit_chart());
        context_action("chart-delete",()=>delete_chart());
        context_action("reset-columns",()=>{
            doc.begin_edit();for(int c=grid.first_col;c<=grid.last_col;c++)doc.set_size(true,c,(int)SheetDocument.DEFAULT_COL_WIDTH);doc.end_edit();
        });
        context_action("reset-rows",()=>{
            doc.begin_edit();for(int r=grid.first_row;r<=grid.last_row;r++)doc.set_size(false,r,(int)SheetDocument.DEFAULT_ROW_HEIGHT);doc.end_edit();
        });
        var initial = new SheetsTab (); initial.document = doc; documents.add(initial); rebuild_tabs(); watch_document();
        close_request.connect(()=>{if(closing)return false;if(!tab_busy)confirm_close.begin();return true;});
        if(sample)load_sample();update_title();
        sync_selection();grid.grab_focus();
    }
    private void action(GLib.Menu menu,string label,string name,string icon,owned SheetsAction cb,bool enabled=true){
        var a=new SimpleAction(name,null);a.set_enabled(enabled);a.activate.connect(()=>cb());add_action(a);
        var item=new GLib.MenuItem(label,"win."+name);if(icon!="")item.set_icon(new ThemedIcon(icon));menu.append_item(item);
    }
    private void context_action(string name,owned SheetsAction cb){
        var a=new SimpleAction(name,null);a.activate.connect(()=>cb());add_action(a);
    }
    private void context_item(GLib.Menu menu,string label,string name,string icon=""){
        var item=new GLib.MenuItem(label,"win."+name);
        if(icon!="")item.set_icon(new ThemedIcon(icon));
        menu.append_item(item);
    }
    private void show_context_menu(double x,double y,int region){
        if(tab_busy)return;
        commit_formula();
        var menu=new GLib.Menu();
        if(region==4){
            context_item(menu,"Edit chart…","chart-edit","document-edit-symbolic");
            context_item(menu,"Delete chart","chart-delete","edit-delete-symbolic");
            show_popover(menu,x,y);return;
        }
        var clipboard=new GLib.Menu();
        if(region==0&&grid.first_row==grid.last_row&&grid.first_col==grid.last_col)
            context_item(clipboard,"Edit cell","edit-cell","document-edit-symbolic");
        context_item(clipboard,"Cut","cut","edit-cut-symbolic");
        context_item(clipboard,"Copy","copy","edit-copy-symbolic");
        context_item(clipboard,"Paste","paste","edit-paste-symbolic");
        context_item(clipboard,"Clear contents","clear","edit-clear-symbolic");
        menu.append_section(null,clipboard);
        if(region==0){
            var fill=new GLib.Menu();
            if(grid.first_row!=grid.last_row)context_item(fill,"Fill down","fill-down","go-down-symbolic");
            if(grid.first_col!=grid.last_col)context_item(fill,"Fill right","fill-right","go-next-symbolic");
            if(fill.get_n_items()>0)menu.append_section(null,fill);
            var fmt=new GLib.Menu();
            context_item(fmt,"Bold","bold","format-text-bold-symbolic");
            context_item(fmt,"Italic","italic","format-text-italic-symbolic");
            context_item(fmt,"Underline","underline","format-text-underline-symbolic");
            context_item(fmt,"Text colour…","text-colour","format-text-color-symbolic");
            context_item(fmt,"Fill colour…","fill-colour","color-select-symbolic");
            var alignment=new GLib.Menu();
            context_item(alignment,"Automatic","align-auto");
            context_item(alignment,"Left","align-left","format-justify-left-symbolic");
            context_item(alignment,"Centre","align-centre","format-justify-center-symbolic");
            context_item(alignment,"Right","align-right","format-justify-right-symbolic");
            fmt.append_submenu("Alignment",alignment);
            var borders=new GLib.Menu();
            context_item(borders,"All borders","borders-all","view-grid-symbolic");
            context_item(borders,"Outline borders","borders-outline");
            context_item(borders,"Left border","borders-left");
            context_item(borders,"Top border","borders-top");
            context_item(borders,"Right border","borders-right");
            context_item(borders,"Bottom border","borders-bottom");
            context_item(borders,"No borders","borders-none");
            fmt.append_submenu("Borders",borders);
            var formats=new GLib.Menu();
            string[] names={"General","Number","Thousands","Currency","Percent","Date","Text"};
            for(int i=0;i<names.length;i++)context_item(formats,names[i],"num-"+i.to_string());
            fmt.append_submenu("Number format",formats);
            context_item(fmt,"More decimals","decimals-more");
            context_item(fmt,"Fewer decimals","decimals-fewer");
            context_item(fmt,"Clear formatting","clear-format");
            var formatting=new GLib.Menu();formatting.append_submenu("Format cells",fmt);
            menu.append_section(null,formatting);
        }else{
            var sizes=new GLib.Menu();
            if(region==1){context_item(sizes,"Auto-fit column width","auto-fit","zoom-fit-best-symbolic");context_item(sizes,"Reset column width","reset-columns");}
            if(region==2)context_item(sizes,"Reset row height","reset-rows");
            if(region==3)context_item(sizes,"Reset sizes","reset-sizes");
            menu.append_section(null,sizes);
        }
        var data_menu=new GLib.Menu();
        if(region==0||region==1){
            context_item(data_menu,"Sort A to Z","sort-asc","view-sort-ascending-symbolic");
            context_item(data_menu,"Sort Z to A","sort-desc","view-sort-descending-symbolic");
            context_item(data_menu,"Filter…","filter","view-filter-symbolic");
            context_item(data_menu,"Chart from selection…","chart","office-chart-bar-symbolic");
        }
        if(doc.hidden_count>0)context_item(data_menu,"Show all rows","clear-filter");
        var panes=new GLib.Menu();
        context_item(panes,"Freeze top row","freeze-row");
        context_item(panes,"Freeze first column","freeze-col");
        if(region==0)context_item(panes,"Freeze panes at selection","freeze-selection","view-pin-symbolic");
        if(doc.frozen_rows>0||doc.frozen_cols>0)context_item(panes,"Unfreeze panes","unfreeze");
        data_menu.append_submenu("Freeze panes",panes);menu.append_section(null,data_menu);
        var history=new GLib.Menu();
        if(doc.can_undo)context_item(history,"Undo","undo","edit-undo-symbolic");
        if(doc.can_redo)context_item(history,"Redo","redo","edit-redo-symbolic");
        if(region!=3)context_item(history,"Select all","select-all","edit-select-all-symbolic");
        if(history.get_n_items()>0)menu.append_section(null,history);
        show_popover(menu,x,y);
    }
    private void show_popover(GLib.Menu menu,double x,double y){
        var pop=new Gtk.PopoverMenu.from_model(menu);pop.set_parent(grid);pop.has_arrow=false;
        Gdk.Rectangle rect={(int)x,(int)y,1,1};pop.pointing_to=rect;
        pop.closed.connect(()=>{Idle.add(()=>{pop.unparent();return GLib.Source.REMOVE;});});
        pop.popup();
    }
    private Gtk.Button tool(string icon,string tip,owned SheetsAction cb){
        var b=new Gtk.Button.from_icon_name(icon); b.add_css_class("flat");b.add_css_class("tool");b.tooltip_text=tip;b.clicked.connect(()=>cb());return b;
    }
    private Gtk.Button text_tool(string label,string tip,owned SheetsAction cb){
        var b=new Gtk.Button.with_label(label);b.add_css_class("flat");b.add_css_class("tool");b.tooltip_text=tip;b.clicked.connect(()=>cb());return b;
    }
    private void setup_toggle(Gtk.ToggleButton b,string tip,string key){b.tooltip_text=tip;b.toggled.connect(()=>{if(!syncing)toggle_format(key);});}
    private void set_zoom(double z){
        z=double.max(0.5,double.min(2.0,z));grid.zoom=z;zoom_label.label="%d%%".printf((int)Math.round(z*100));grid.queue_draw();
    }
    private SheetFormat current_format(){var cell=doc.cell(grid.row,grid.column);return cell!=null&&cell.format!=null?cell.format.copy():new SheetFormat();}
    private void finish_editing(){
        if(editing)end_edit(true,0,0,false);commit_formula();
    }
    private void make_chart(){
        if(tab_busy)return;finish_editing();
        int r1=grid.first_row,c1=grid.first_col;
        int r2=int.min(grid.last_row,int.max(0,doc.used_rows-1));
        int c2=int.min(grid.last_col,int.max(0,doc.used_cols-1));
        if(grid.first_row==grid.last_row&&grid.first_col==grid.last_col)
            SheetChartData.region(doc,grid.row,grid.column,out r1,out c1,out r2,out c2);
        var data=SheetChartData.from_range(doc,r1,c1,r2,c2);
        if(data==null){
            Crimson.tell.begin(this,"Chart","Select a block of cells that contains numbers (with headings in the first row and labels in the first column if you like), then try again.");
            return;
        }
        var target=doc;
        var chart=new SheetChartWindow(this,data);chart.modal=true;tab_busy=true;
        chart.close_request.connect(()=>{finish_busy();return false;});
        chart.accepted.connect((kind,title)=>{
            if(doc!=target)return;
            int col=c2+2,row=r1;
            if(col>=SheetDocument.MAX_COLS-5){col=c1;row=int.min(SheetDocument.MAX_ROWS-1,r2+2);}
            // Stagger multiple charts rather than putting each one at the same anchor.
            for(int i=0;i<doc.chart_count;i++){
                var item=doc.chart_at(i);if(item!=null&&item.col==col&&item.row==row)row=int.min(SheetDocument.MAX_ROWS-1,row+13);
            }
            var item=new SheetEmbeddedChart(r1,c1,r2,c2,row,col,kind,title);
            if(!doc.add_chart(item)){Crimson.tell.begin(this,"Chart","This worksheet already has the maximum of 32 charts.");return;}
            grid.focus_chart(doc.chart_count-1);status.label="Chart inserted. Drag to move or resize; double-click to edit.";
        });
        chart.present();
    }
    private void edit_chart(){
        if(tab_busy)return;
        int index=grid.selected_chart;var item=doc.chart_at(index);if(item==null)return;
        var data=item.data_for(doc);
        if(data==null)data=new SheetChartData();
        var target=doc;
        var chart=new SheetChartWindow(this,data,item);chart.modal=true;tab_busy=true;
        chart.close_request.connect(()=>{finish_busy();return false;});
        chart.accepted.connect((kind,title)=>{
            if(doc!=target||doc.chart_at(index)!=item)return;
            doc.update_chart(index,item.with_style(kind,title));
            grid.focus_chart(index);
        });
        chart.present();
    }
    private void delete_chart(){
        int index=grid.selected_chart;if(index<0)return;
        grid.selected_chart=-1;
        if(doc.remove_chart(index)){grid.queue_draw();status.label="Chart deleted.";}
    }
    private void sort_selected(bool ascending){
        finish_editing();
        int used=doc.used_rows,used_c=doc.used_cols;
        if(used<2||used_c<1)return;
        int key=grid.anchor_col,r1=grid.first_row,r2=int.min(grid.last_row,used-1);
        int c1=grid.first_col,c2=int.min(grid.last_col,used_c-1);
        if(c1>=c2){c1=0;c2=used_c-1;}
        if(key<c1||key>c2)key=c1;
        if(r2-r1<1){r1=0;r2=used-1;}
        bool heading=r1==0&&doc.looks_like_header(r1,c1,c2,r2);
        if(heading)r1++;
        if(r2<=r1)return;
        bool had_filter=doc.hidden_count>0;
        if(!doc.sort_rows(r1,r2,c1,c2,key,ascending)){status.label="Select a smaller range to sort.";return;}
        grid.refresh_layout();grid.grab_focus();
        status.label="Sorted by column "+SheetDocument.column_name(key)+(ascending?" A to Z":" Z to A")+(heading?" (heading row kept)":"")+". Formulas keep their original references."+(had_filter?" Filter cleared.":"");
    }
    private void populate_filter_columns(uint selected){
        int cols=int.max(1,doc.used_cols);string[] names={};
        for(int c=0;c<cols;c++){
            var cell=doc.cell(0,c);
            string head=SheetDisplay.formatted(grid.formula.evaluate(0,c),cell!=null?cell.format:null);
            if(head.char_count()>18)head=head.substring(0,head.index_of_nth_char(18))+"…";
            names+=SheetDocument.column_name(c)+(head!=""?"  —  "+head:"");
        }
        filter_col.model=new Gtk.StringList(names);filter_col.selected=(uint)int.min((int)selected,cols-1);
    }
    private void show_filter(){
        finish_editing();populate_filter_columns((uint)grid.anchor_col);
        filter_scroll.visible=true;filter_value.grab_focus();
    }
    private void apply_filter_now(){
        finish_editing();
        int col=filter_col.selected<SheetDocument.MAX_COLS?(int)filter_col.selected:0;
        int op=filter_op.selected<filter_ops.length?(int)filter_op.selected:0;
        int count=doc.apply_filter(col,filter_ops[op],filter_value.text,1,doc.used_rows-1);
        grid.refresh_layout();sync_selection();grid.grab_focus();
        status.label=count==0?"Every row matches.":"%d row(s) hidden by the filter.".printf(count);
    }
    private void clear_filter(){
        finish_editing();doc.clear_filter();grid.refresh_layout();grid.grab_focus();status.label="All rows are visible.";
    }
    private void freeze(string how){
        finish_editing();
        int r=doc.frozen_rows,c=doc.frozen_cols;
        switch(how){
        case "row":r=1;break;
        case "col":c=1;break;
        case "selection":r=grid.anchor_row;c=grid.anchor_col;break;
        case "toggle":if(r>0||c>0){r=0;c=0;}else r=1;break;
        default:r=0;c=0;break;
        }
        doc.freeze(r,c);grid.reset_scroll();grid.grab_focus();
        status.label=r==0&&c==0?"Panes unfrozen.":"Frozen: %d row(s), %d column(s).".printf(r,c);
    }
    private void show_colour_palette(bool fill){
        // Menu actions may activate while their own popover is closing.
        var target=doc;int r1=grid.first_row,c1=grid.first_col,r2=grid.last_row,c2=grid.last_col;
        Idle.add(()=>{
            if(target!=doc||tab_busy||closing)return Source.REMOVE;
            if(colour_popup!=null)colour_popup.popdown();
            var pop=new Gtk.Popover();colour_popup=pop;pop.has_arrow=false;pop.set_parent(grid);
            pop.child=SheetsColour.palette(fill?"No fill":"Automatic colour",value=>{
                pop.popdown();
                if(target!=doc)return;
                grid.select_range(r1,c1,r2,c2);apply_format(f=>{if(fill)f.fill=value;else f.color=value;});
            });
            int x,y,w,h;grid.cell_position(out x,out y,out w,out h);
            Gdk.Rectangle rect={x.clamp(0,int.max(0,grid.get_width()-1)),y.clamp(0,int.max(0,grid.get_height()-1)),1,1};pop.pointing_to=rect;
            pop.closed.connect(()=>{if(colour_popup==pop)colour_popup=null;Idle.add(()=>{pop.unparent();return Source.REMOVE;});});
            pop.popup();return Source.REMOVE;
        });
    }
    private void apply_borders(string mode){
        if(!doc.set_borders(grid.first_row,grid.first_col,grid.last_row,grid.last_col,mode))status.label="Select a smaller range to format.";
        grid.grab_focus();
    }
    private void apply_format(FormatAction cb){
        if((int64)(grid.last_row-grid.first_row+1)*(grid.last_col-grid.first_col+1)>1000000){status.label="Select a smaller range to format.";sync_selection();status.label="Select a smaller range to format.";return;}
        doc.begin_edit();for(int r=grid.first_row;r<=grid.last_row;r++)for(int c=grid.first_col;c<=grid.last_col;c++){var cell=doc.cell(r,c);var f=cell!=null&&cell.format!=null?cell.format.copy():new SheetFormat();cb(f);doc.set_format(r,c,f);}doc.end_edit();sync_selection();grid.grab_focus();
    }
    private void toggle_format(string key){var f=current_format();bool value=key=="bold"?!f.bold:key=="italic"?!f.italic:!f.underline;apply_format(g=>{if(key=="bold")g.bold=value;else if(key=="italic")g.italic=value;else g.underline=value;});}
    private void decimals(int delta){apply_format(f=>{if(f.number_format==SheetNumberFormat.DATE||f.number_format==SheetNumberFormat.TEXT)return;if(f.number_format==SheetNumberFormat.GENERAL)f.number_format=SheetNumberFormat.NUMBER;f.decimals=int.max(0,int.min(10,(f.decimals<0?(f.number_format==SheetNumberFormat.PERCENT?0:2):f.decimals)+delta));});}
    private void commit_formula(){if(!formula_pending)return;formula_pending=false;doc.enter(formula_r,formula_c,formula_entry.text);}
    private void sync_selection(){
        if(formula_pending)commit_formula();
        syncing=true;address.label=SheetDocument.address(grid.row,grid.column);formula_entry.text=doc.raw(grid.row,grid.column);
        var value = SheetDisplay.formatted (grid.formula.evaluate (grid.row, grid.column), current_format ());
        string range = grid.first_row == grid.last_row && grid.first_col == grid.last_col ? "" :
            " in " + SheetDocument.address (grid.first_row, grid.first_col) + " through " +
            SheetDocument.address (grid.last_row, grid.last_col);
        grid.update_property (Gtk.AccessibleProperty.LABEL, "Cell " + address.label + range,
                              Gtk.AccessibleProperty.DESCRIPTION, value == "" ? "Blank" : value, -1);
        formula_entry.update_property (Gtk.AccessibleProperty.LABEL, "Formula for " + address.label, -1);
        editor.update_property (Gtk.AccessibleProperty.LABEL, "Edit " + address.label, -1);
        var f=current_format();bold.active=f.bold;italic.active=f.italic;underline.active=f.underline;num_format.selected=(uint)f.number_format;text_colour.set_colour(f.color);fill_colour.set_colour(f.fill);
        if(doc.hidden_count>0)filter_button.add_css_class("accent");else filter_button.remove_css_class("accent");
        if(doc.frozen_rows>0||doc.frozen_cols>0)freeze_button.add_css_class("accent");else freeze_button.remove_css_class("accent");
        status.label=grid.first_row==grid.last_row&&grid.first_col==grid.last_col?"Ready":"%d rows × %d columns".printf(grid.last_row-grid.first_row+1,grid.last_col-grid.first_col+1);syncing=false;
    }
    private void begin_edit(string? initial){
        if(editing)return;edit_r=grid.row;edit_c=grid.column;int x,y,w,h;grid.cell_position(out x,out y,out w,out h);
        editor.margin_start=int.max(0,x);editor.margin_top=int.max(0,y);editor.set_size_request(int.max(w,96),h);
        editor.text=initial??doc.raw(edit_r,edit_c);editing=true;editor.visible=true;editor.grab_focus();editor.set_position(-1);
    }
    private void end_edit(bool commit,int dr,int dc,bool refocus=true){
        if(!editing)return;editing=false;if(commit)doc.enter(edit_r,edit_c,editor.text);editor.visible=false;grid.select(edit_r+dr,edit_c+dc);if(refocus)grid.grab_focus();
    }
    private void clear_cells(){doc.clear_range(grid.first_row,grid.first_col,grid.last_row,grid.last_col);}
    private void fill_selection(bool down){
        int r1=grid.first_row,c1=grid.first_col,r2=grid.last_row,c2=grid.last_col;
        if(down&&r1==r2||!down&&c1==c2)return;
        if(!doc.fill(r1,c1,down?r1:r2,down?c2:c1,r1,c1,r2,c2,false))status.label="Select a smaller range to fill.";
    }
    private void copy(bool cut){
        int r1=grid.first_row,c1=grid.first_col,r2=grid.last_row,c2=grid.last_col;
        // A whole-row/column copy includes the populated rectangle, not millions of empty fields.
        if(r1==0&&r2==SheetDocument.MAX_ROWS-1)r2=int.max(0,doc.used_rows-1);
        if(c1==0&&c2==SheetDocument.MAX_COLS-1)c2=int.max(0,doc.used_cols-1);
        if((int64)(r2-r1+1)*(c2-c1+1)>1000000){status.label="Select a smaller range to copy.";return;}
        clipboard_block=new SheetBlock(doc,r1,c1,r2,c2);clipboard_cut=cut;
        var text=new StringBuilder();
        for(int r=r1;r<=r2;r++){
            if(r>r1)text.append_c('\n');
            for(int c=c1;c<=c2;c++){
                if(c>c1)text.append_c('\t');
                string raw=doc.raw(r,c);
                if(raw.contains("\t")||raw.contains("\n")||raw.contains("\r")||raw.contains("\""))raw="\""+raw.replace("\"","\"\"")+"\"";
                text.append(raw);
            }
        }
        get_clipboard().set_text(text.str);
        clipboard_provider=get_clipboard().get_content();
        if(cut)clear_cells();
    }
    private async void paste(){
        try{
            int r0=grid.row,c0=grid.column;var target=doc;var clipboard=get_clipboard();
            if(clipboard_block!=null&&clipboard_provider!=null&&clipboard.get_content()==clipboard_provider){
                if(!clipboard_block.paste(doc,r0,c0,!clipboard_cut)){status.label="Clipboard range does not fit.";return;}
                grid.select_range(r0,c0,r0+clipboard_block.rows-1,c0+clipboard_block.cols-1);
                if(clipboard_cut){clipboard_cut=false;clipboard_block=null;clipboard_provider=null;}return;
            }
            string? text=yield clipboard.read_text_async(null);if(text==null||target!=doc)return;
            var imported=SheetsDelimited.parse(text,'\t',false);
            int rows=int.max(1,imported.used_rows),cols=int.max(1,imported.used_cols);
            if(!SheetDocument.valid(r0+rows-1,c0+cols-1)){status.label="Clipboard range does not fit.";return;}
            if((int64)rows*cols>1000000){status.label="Clipboard range is too large.";return;}
            doc.begin_edit();for(int r=0;r<rows;r++)for(int c=0;c<cols;c++)doc.enter(r0+r,c0+c,imported.raw(r,c));doc.end_edit();
            grid.select_range(r0,c0,r0+rows-1,c0+cols-1);
        }catch(Error e){status.label=e.message;}
    }
    private void update_title(){
        string file=path==null?"Untitled":Path.get_basename(path);string name=file;
        int dot=name.last_index_of_char('.');if(path!=null&&dot>0)name=name.substring(0,dot);
        name_label.label=name;title=(dirty?"● ":"")+name+" — Sheets";
        string[] bits={};bits+=dirty?"Edited":(path==null?"Not saved yet":"Saved");
        if(path!=null){string ext=file.substring(file.last_index_of_char('.')+1).up();if(dot>0)bits+=ext;bits+=Path.get_dirname(path).replace(Environment.get_home_dir(),"~");}
        state_label.label=string.joinv(" · ",bits);
        if(documents.length>0 && documents[active_tab].label!=null)documents[active_tab].label.label=(dirty?"• ":"")+file;
    }
    private async bool discard(){
        if(!dirty)return true;
        int answer=yield Crimson.ask(this,"Save changes?","The spreadsheet has unsaved edits.",{"Cancel","Don't save","Save"},0,2);
        if(answer==2)return yield save_document(false);
        return answer==1;
    }
    private Gtk.FileFilter format_filter(string name,string[] patterns){
        var f=new Gtk.FileFilter();f.name=name;foreach(string pattern in patterns)f.add_pattern(pattern);return f;
    }
    private async void choose_open(){
        if(tab_busy)return;tab_busy=true;
        try{
            var d=new Gtk.FileDialog();d.title="Open spreadsheet";
            var filters=new GLib.ListStore(typeof(Gtk.FileFilter));
            filters.append(format_filter("Spreadsheets",{"*.xlsx","*.ods","*.csv","*.tsv","*.txt","*.XLSX","*.ODS","*.CSV","*.TSV"}));d.filters=filters;
            var file=yield d.open(this,null);string? p=file.get_path();if(p!=null)yield load_file(p);
        }catch(Error e){if(!(e is Gtk.DialogError.DISMISSED))Crimson.tell.begin(this,"Couldn't open spreadsheet",e.message);}
        finish_busy();
    }
    public void open_path(string p){open_paths({p});}
    public void open_paths(string[] paths){
        if(closing)return;
        foreach(string p in paths)pending_paths.add(p);
        if(!tab_busy)drain_open_paths.begin();
    }
    private async void drain_open_paths(){
        if(tab_busy||closing||pending_paths.length==0)return;
        tab_busy=true;
        while(!closing&&pending_paths.length>0){
            string p=pending_paths[0];pending_paths.remove_index(0);
            yield load_file(p);
        }
        tab_busy=false;
    }
    private void finish_busy(){
        tab_busy=false;
        if(!closing&&pending_paths.length>0)Idle.add(()=>{drain_open_paths.begin();return Source.REMOVE;});
    }
    private async void load_file(owned string p){
        try{
            stash_tab();
            p=Filename.canonicalize(p);
            for(int i=0;i<documents.length;i++)if(documents[i].path==p){switch_tab(i);return;}
            string ext=p.down();SheetDocument loaded;
            if(ext.has_suffix(".xlsx"))loaded=SheetsXlsx.open(p);
            else if(ext.has_suffix(".ods"))loaded=SheetsOds.open(p);
            else if(ext.has_suffix(".csv")||ext.has_suffix(".tsv")||ext.has_suffix(".txt"))loaded=SheetsDelimited.open(p);
            else throw new SheetsFileError.UNSUPPORTED("Choose an XLSX, ODS, CSV or TSV spreadsheet.");
            var t=new SheetsTab();t.document=loaded;t.path=p;
            if(documents.length==1&&path==null&&!dirty&&!doc.can_undo&&doc.used_rows==0){documents.remove_index(0);documents.add(t);load_tab(0);}
            else{documents.add(t);load_tab((int)documents.length-1);}
            shell_call("AddRecentDocument",new Variant("(s)",p));
            if(loaded.import_notice!="")yield Crimson.tell(this,"Workbook opened with limitations",loaded.import_notice);
        }catch(Error e){yield Crimson.tell(this,"Couldn't open spreadsheet",e.message);}
    }
    private async void save_active(bool as_new){
        if(tab_busy)return;tab_busy=true;stash_tab();yield save_document(as_new);finish_busy();
    }
    private string save_name(){
        if(path==null)return "Spreadsheet.xlsx";
        string name=Path.get_basename(path);
        return name.down().has_suffix(".ods")?name.substring(0,name.length-4)+".xlsx":name;   // opened here, saved as a workbook
    }
    private async bool save_document(bool as_new){
        try{
            string? dest=as_new||doc.requires_save_as?null:path;
            if(dest==null){
                var d=new Gtk.FileDialog();d.title="Save spreadsheet";d.initial_name=save_name();
                var filters=new GLib.ListStore(typeof(Gtk.FileFilter));
                filters.append(format_filter("Excel workbook",{"*.xlsx"}));filters.append(format_filter("Comma-separated values",{"*.csv"}));filters.append(format_filter("Tab-separated values",{"*.tsv"}));d.filters=filters;
                var file=yield d.save(this,null);dest=file.get_path();
            }
            if(dest==null)return false;dest=Filename.canonicalize(dest);
            string ext=dest.down();
            if(!ext.has_suffix(".xlsx")&&!ext.has_suffix(".csv")&&!ext.has_suffix(".tsv")&&!ext.has_suffix(".txt"))dest+=".xlsx";
            if(doc.requires_save_as&&dest==path){yield Crimson.tell(this,"Choose a new file","This workbook contains features that Sheets cannot preserve. The original has not been changed.");return false;}
            for(int i=0;i<documents.length;i++)if(i!=active_tab&&documents[i].path==dest){yield Crimson.tell(this,"File already open","Choose a different destination or close the other document first.");return false;}
            if(!dest.down().has_suffix(".xlsx")&&(doc.has_formatting()||doc.has_formulas())){
                int answer=yield Crimson.ask(this,"Save as plain text?","CSV and TSV export calculated values. Formulas, charts and cell formatting will not be preserved; use XLSX to keep them.",{"Cancel","Save anyway"});
                if(answer!=1)return false;
            }
            if(dest.down().has_suffix(".xlsx"))SheetsXlsx.save(doc,dest);else SheetsDelimited.save(doc,dest);
            path=dest;doc.requires_save_as=false;doc.import_notice="";dirty=false;stash_tab();update_title();
            shell_call("AddRecentDocument",new Variant("(s)",dest));return true;
        }catch(Error e){if(!(e is Gtk.DialogError.DISMISSED))yield Crimson.tell(this,"Couldn't save spreadsheet",e.message);return false;}
    }
    private void watch_document(){
        doc_handler=doc.changed.connect(()=>{dirty=true;grid.refresh_layout();sync_selection();update_title();});
    }
    private void stash_tab(){
        if(editing)end_edit(true,0,0,false);
        commit_formula();
        var t=documents[active_tab];t.document=doc;t.dirty=dirty;t.path=path;
        t.row=grid.row;t.column=grid.column;t.anchor_row=grid.anchor_row;t.anchor_col=grid.anchor_col;
        t.scroll_x=grid.horizontal.value;t.scroll_y=grid.vertical.value;t.zoom=grid.zoom;
        t.filter_open=filter_scroll.visible;t.filter_col=filter_col.selected;t.filter_op=filter_op.selected;t.filter_value=filter_value.text;
    }
    private void load_tab(int index){
        if(doc_handler!=0)doc.disconnect(doc_handler);
        active_tab=index;var t=documents[index];doc=t.document;dirty=t.dirty;path=t.path;
        grid.attach_document(doc,t.row,t.column,t.anchor_row,t.anchor_col,t.scroll_x,t.scroll_y,t.zoom);
        watch_document();set_zoom(t.zoom);populate_filter_columns(t.filter_col);filter_op.selected=t.filter_op;filter_value.text=t.filter_value;filter_scroll.visible=t.filter_open;rebuild_tabs();sync_selection();update_title();grid.grab_focus();
    }
    private void switch_tab(int index){if(index==active_tab)return;stash_tab();load_tab(index);}
    private void rebuild_tabs(){
        while(tab_strip.get_first_child()!=null)tab_strip.remove(tab_strip.get_first_child());
        for(int i=0;i<documents.length;i++){
            int index=i;var t=documents[i];var tab=new Gtk.Box(Gtk.Orientation.HORIZONTAL,2);tab.add_css_class("deck-tab");tab.add_css_class("office-tab");
            if(i==active_tab)tab.add_css_class("on");
            var select=new Gtk.Button();select.add_css_class("flat");select.add_css_class("tab-select");
            var face=new Gtk.Box(Gtk.Orientation.HORIZONTAL,5);var pic=new Gtk.Image.from_paintable(picture("sheets"));pic.pixel_size=18;face.append(pic);
            var label=new Gtk.Label((t.dirty?"• ":"")+(t.path==null?"Untitled":Path.get_basename(t.path)));label.ellipsize=Pango.EllipsizeMode.END;label.max_width_chars=24;label.add_css_class("caption");t.label=label;face.append(label);select.child=face;
            select.clicked.connect(()=>{if(!tab_busy)switch_tab(index);});tab.append(select);
            var shut=tool("window-close-symbolic","Close spreadsheet tab",()=>{if(!tab_busy)close_tab.begin(index);});shut.add_css_class("tab-close");shut.valign=Gtk.Align.CENTER;tab.append(shut);
            tab_strip.append(tab);
        }
        tab_strip.append(tool("list-add-symbolic","New spreadsheet tab (Ctrl+N)",()=>new_sheet()));tab_bar.visible=documents.length>1;
    }
    private async void close_tab(int index){
        if(tab_busy)return;tab_busy=true;stash_tab();int previous=active_tab;switch_tab(index);
        if(!(yield discard())){switch_tab(previous);finish_busy();return;}
        if(documents.length==1){closing=true;close();return;}
        documents.remove_index(index);
        load_tab(previous==index?int.min(index,(int)documents.length-1):previous>index?previous-1:previous);finish_busy();
    }
    private async void confirm_close(){
        if(tab_busy)return;tab_busy=true;stash_tab();int previous=active_tab;
        for(int i=0;i<documents.length;i++){switch_tab(i);if(!(yield discard())){switch_tab(previous);finish_busy();return;}}
        closing=true;close();
    }
    private void new_sheet(){
        if(tab_busy)return;stash_tab();documents.add(new SheetsTab());load_tab((int)documents.length-1);
    }
    private void load_sample(){
        string[,] values={{"Item","Quantity","Unit price","Total"},{"Paper","10","3.5","=B2*C2"},{"Folders","5","2.25","=B3*C3"},{"Pens","12","1.5","=B4*C4"},{"Total","","","=SUM(D2:D4)"}};
        doc.begin_edit();for(int r=0;r<5;r++)for(int c=0;c<4;c++){doc.set_raw(r,c,values[r,c]);if(r==0||r==4){var f=new SheetFormat();f.bold=true;doc.set_format(r,c,f);}}doc.end_edit();doc.clear_history();dirty=false;update_title();
    }
}
}
int main(string[] args){return Utility.run("org.redstaros.Sheets",args,(app,sample)=>new Utility.SheetsWindow(app,sample));}
