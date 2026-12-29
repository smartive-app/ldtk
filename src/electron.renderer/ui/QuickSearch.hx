package ui;

class QuickSearch {
	public var jWrapper : js.jquery.JQuery;
	public var jSearch(default,null) : js.jquery.JQuery;
	var jList : js.jquery.JQuery;
	var jClear : js.jquery.JQuery;
	var softMatching : Bool;


	public function new(softMatching=true, jList:js.jquery.JQuery, ?jTarget:js.jquery.JQuery) {
		this.softMatching = softMatching;
		
		jWrapper = new J('<div class="quickSearch"></div>');
		if( jTarget!=null )
			jWrapper.appendTo(jTarget);
		this.jList = jList;

		jClear = new J('<span class="icon clear"></span>');
		jClear.appendTo(jWrapper);
		jClear.hide();

		jSearch = new J('<input type="text" class="quickSearch"/>');
		jSearch.appendTo(jWrapper);
		jSearch.attr("placeholder", "Search...");
		jSearch.attr("aria-label", "Search");

		jSearch.keydown( (ev:js.jquery.Event)->{
			switch ev.key {
				case "Escape" if( jSearch.val()!="" ):
					ev.preventDefault();
					ev.stopPropagation();
					clear();
				case _:
			}
		});

		jSearch.on("input", _->run());
		jClear.click( _->clear());
	}

	public inline function clear() {
		run("");
	}

	public dynamic function onSearch(rawQuery:String) {}

	public function run(?searchOverride:String) {
		if( searchOverride!=null )
			jSearch.val(searchOverride);

		var raw = Std.string(jSearch.val());
		var query = JsTools.cleanUpSearchString(raw);
		jClear.toggle(raw.length>0);

		// A tile atlas has no DOM row per tile. Its search callback supplies the results.
		if( jList!=null ) {
			if( query.length==0 )
				jList.find(".searchMatched, .searchDiscarded").removeClass("searchMatched searchDiscarded");
			else {
				jList.find(".subList").removeClass("searchMatched searchDiscarded");
				// Avoid a layout and a scan of all visible siblings for every item. Matching
				// rows reopen their tag groups temporarily without changing saved folds.
				jList.find("li:not(.subList)").each((_,e)->{
					var match = !e.classList.contains("collapser") && JsTools.searchStringMatches(query, e.textContent, softMatching);
					e.classList.toggle("searchMatched",match);
					e.classList.toggle("searchDiscarded",!match);
					if( match ) {
						var group = e.closest(".subList");
						if( group!=null ) group.classList.add("searchMatched");
					}
				});
				jList.find(".subList:not(.searchMatched)").addClass("searchDiscarded");
			}
		}
		onSearch(raw);
	}
}
