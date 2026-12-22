#import "Search.h"
#import "Style.h"
#import "Shelf.h"
#import "YTData.h"

// Measures (measure_search/state_1_enter.json and later states):
//   text box 1656x84 at (192, 60), rgb(72,72,72); search icon 48px at (204, 79), rgb(241,241,241); text at
//   (277, 68) 1557x71, Roboto 36px white; the empty box shows "Search" in rgb(117,117,117) (pixel of the screenshot);
//   letter keys 58x57 at x 705 + 71.83 * column (7 columns), y 176 + 72 * row (4 rows); their letter Roboto 42px
//   upper case, centred, 6 below the key's top, 51 high, rgb(163,163,163); the focused key rgb(225,225,225) with the
//   letter rgb(33,33,33);
//   right column: delete 71x68 at (1242, 173), glyph e930 47.04px; CLEAR 126x61 at (1243, 248), &123 102x61 at
//   (1243, 320), labels Roboto Bold 35.28px rgb(185,185,185) at +8 +9;
//   SPACE 117x50 at (778, 477), label Bold 36px at +4 +4; SEARCH 139x43 at (995, 481), label filling it;
//   the results, focused: a shelf at y 0 (div#search-results.shelf), the controls faded and moved over 0.25 s
//   ("transition: opacity 0.25s, transform 0.25s"). Where the results shelf sits before it is focused was not
//   measured (the PC copy's search page drew nothing there in the measuring runs): placed under the keyboard, at 600.
static const CGFloat kResultsY = 600;
// Suggestions (measure_2018_suggest*/: serve.py proxies the client's /complete/search, typed "mil" on the keyboard):
//   "Suggestions:" Roboto 28.8px rgb(128,128,128) at (189.12, 157.19), 64.78 high; rows from y 215.48 every 58.57,
//   50.66 high, 515.66 wide at x 170.41; in each a pill from x 186.23, radius 7.92, rgba(0,0,0,.5), text 15.84 in
//   from its sides and 6.33 down, Roboto 31.68px, 38 high: the typed part rgb(163,163,163), the rest rgb(240,240,240);
//   focused, the pill rgb(254,254,254) with all of it rgb(33,33,33). Left from the keyboard's first column goes to
//   the first suggestion, Right back to the keyboard. The client lists up to 10 (to y 793); its results then sit
//   under them, ours at kResultsY, so only the rows that end above it are shown (6).
// Recent searches (17499bfb app-prod.js, its suggestions model and searchHistoryService; app-prod.css): with nothing
// typed the list shows the recent searches instead, titled "Recent Searches", each with the history glyph (e92d,
// youtube-icons at 0.75em = 23.76px, #f0f0f0, 0.25em = 5.94 to its right, centred on the line); typed suggestions that
// are recent searches get the glyph too. The client cut the texts by characters, not width: a recent search at 24
// ("…" after), a typed suggestion at 24 (21 with the glyph) with its typed part shortened first (ADa, see clip()).
// A search is kept when one of its results is chosen (the client's "select"). Signed in, the 2018 client asked the
// server for the empty list instead (the account's history); this port shows the TV's own list either way.
static const NSUInteger kMaxSuggestions = 6;
#define kIconRecent @"\ue92d"

typedef NS_ENUM(int, KeyKind) { KeyChar, KeyDelete, KeyClear, KeyNumbers, KeySpace, KeySearch };

@interface Key : NSObject
@property (nonatomic) KeyKind kind;
@property (nonatomic, copy) NSString *text;   // KeyChar
@property (nonatomic, strong) UIView *view;   // the highlighted box; its label is subview 0
@end
@implementation Key
@end

@implementation Search {
	UIView *_controls;     // text box and keyboard: faded when the results have the focus
	UILabel *_text;
	NSMutableString *_query;
	NSArray *_grid;        // rows of Key: 4 letter rows of 8 (7 letters, then delete / clear / &123 / none), then space, search
	NSInteger _row, _col;
	Shelf *_results;
	BOOL _inResults;
	NSUInteger _generation;   // the search whose answer is wanted
	UILabel *_suggestTitle;
	NSMutableArray *_suggestRows;   // UIView pills, the label as subview 0
	NSArray *_suggestions;          // the strings shown
	BOOL _recent;                   // they are the recent searches (nothing typed)
	NSInteger _suggested;           // the focused suggestion, -1 when the keyboard has the focus
	NSUInteger _suggestGeneration;
}

static Key *makeKey(KeyKind kind, NSString *text, CGRect box, CGRect labelFrame, UIFont *font, UIView *parent)
{
	Key *k = [Key new];
	k.kind = kind;
	k.text = text;
	k.view = [[UIView alloc] initWithFrame:box];
	UILabel *l = MakeLabel(labelFrame, font, kind == KeyChar ? RGB(163, 163, 163) : RGB(185, 185, 185), nil);
	if(kind == KeyDelete) { l.text = kIconDelete; l.textColor = RGB(163, 163, 163); }
	else l.text = kind == KeyChar ? text.uppercaseString : text;
	l.textAlignment = NSTextAlignmentCenter;
	l.lineBreakMode = NSLineBreakByClipping;   // "CLEAR" in Roboto Bold came out a few pixels wider than the measured box and was cut to "CLE..."
	[k.view addSubview:l];
	[parent addSubview:k.view];
	return k;
}

- (instancetype)initWithFrame:(CGRect)frame
{
	if(!(self = [super initWithFrame:frame])) return nil;
	_controls = [[UIView alloc] initWithFrame:self.bounds];
	[self addSubview:_controls];
	UIView *box = [[UIView alloc] initWithFrame:CGRectMake(192, 60, 1656, 84)];
	box.backgroundColor = RGB(72, 72, 72);
	[_controls addSubview:box];
	[_controls addSubview:MakeLabel(CGRectMake(204, 79, 48, 48), Icons(48), RGB(241, 241, 241), kIconSearch)];
	_text = MakeLabel(CGRectMake(277, 68, 1557, 71), Roboto(36), [UIColor whiteColor], nil);
	[_controls addSubview:_text];
	_query = [NSMutableString string];

	NSArray *letters = @[@"abcdefg", @"hijklmn", @"opqrstu", @"vwxyz-'"];
	NSMutableArray *grid = [NSMutableArray array];
	for(NSUInteger r = 0; r < letters.count; r++)
	{
		NSMutableArray *row = [NSMutableArray array];
		for(NSUInteger c = 0; c < 7; c++)
		{
			CGRect keyBox = CGRectMake(705 + 71.83 * c, 176 + 72 * r, 58, 57);
			[row addObject:makeKey(KeyChar, [letters[r] substringWithRange:NSMakeRange(c, 1)], keyBox,
				CGRectMake(0, 6, 58, 51), Roboto(42), _controls)];
		}
		if(r == 0) [row addObject:makeKey(KeyDelete, nil, CGRectMake(1242, 173, 71, 68), CGRectMake(0, 5.17, 71, 56.45), Icons(47.04), _controls)];
		if(r == 1) [row addObject:makeKey(KeyClear, @"CLEAR", CGRectMake(1243, 248, 126, 61), CGRectMake(4, 9, 118, 43), RobotoBold(35.28), _controls)];
		if(r == 2) [row addObject:makeKey(KeyNumbers, @"&123", CGRectMake(1243, 320, 102, 61), CGRectMake(8, 9, 84, 43), RobotoBold(35.28), _controls)];
		[grid addObject:row];
	}
	[grid addObject:@[makeKey(KeySpace, @"SPACE", CGRectMake(778, 477, 117, 50), CGRectMake(4, 4, 110, 43), RobotoBold(36), _controls),
		makeKey(KeySearch, @"SEARCH", CGRectMake(995, 481, 139, 43), CGRectMake(0, 0, 139, 43), RobotoBold(36), _controls)]];
	_grid = grid;
	_suggestTitle = MakeLabel(CGRectMake(189.12, 157.19, 511.19, 64.78), Roboto(28.8), RGB(128, 128, 128), @"Suggestions:");
	_suggestTitle.hidden = YES;
	[_controls addSubview:_suggestTitle];
	_suggestRows = [NSMutableArray array];
	for(NSUInteger i = 0; i < kMaxSuggestions; i++)
	{
		UIView *pill = [[UIView alloc] initWithFrame:CGRectMake(186.23, 215.48 + 58.57 * i, 0, 50.66)];
		pill.layer.cornerRadius = 7.92;
		pill.hidden = YES;
		UILabel *l = MakeLabel(CGRectMake(15.84, 6.33, 0, 38), Roboto(31.68), RGB(240, 240, 240), nil);
		l.lineBreakMode = NSLineBreakByTruncatingTail;
		[pill addSubview:l];
		UILabel *icon = MakeLabel(CGRectMake(15.84, 6.33, 0, 38), Icons(23.76), RGB(240, 240, 240), kIconRecent);
		[icon sizeToFit];
		icon.frame = CGRectMake(15.84, 6.33 + (38 - icon.bounds.size.height) / 2, icon.bounds.size.width, icon.bounds.size.height);
		icon.hidden = YES;
		[pill addSubview:icon];   // subview 1
		[_controls addSubview:pill];
		[_suggestRows addObject:pill];
	}
	_suggested = -1;
	[self reset];
	return self;
}

- (Key *)current { return _grid[_row][_col]; }

- (void)paint:(Key *)k focused:(BOOL)focused
{
	k.view.backgroundColor = focused ? RGB(225, 225, 225) : [UIColor clearColor];
	UILabel *l = k.view.subviews[0];
	l.textColor = focused ? RGB(33, 33, 33) : (k.kind == KeyChar || k.kind == KeyDelete ? RGB(163, 163, 163) : RGB(185, 185, 185));
}

- (void)showText
{
	_text.text = _query.length ? _query : @"Search";
	_text.textColor = _query.length ? [UIColor whiteColor] : RGB(117, 117, 117);
}

// The suggestions for the text so far, shown when they come if the text is still the same; the recent searches for an
// empty text.
- (void)suggest
{
	NSUInteger generation = ++_suggestGeneration;
	if(!_query.length) { [self showSuggestions:YTRecentSearches() recent:YES]; return; }
	YTSuggestions([_query copy], ^(NSArray *suggestions) {
		if(generation == _suggestGeneration) [self showSuggestions:suggestions recent:NO];
	});
}

- (void)showSuggestions:(NSArray *)suggestions recent:(BOOL)recent
{
	if(suggestions.count > kMaxSuggestions) suggestions = [suggestions subarrayWithRange:NSMakeRange(0, kMaxSuggestions)];
	_suggestions = suggestions;
	_recent = recent;
	_suggestTitle.text = recent ? @"Recent Searches" : @"Suggestions:";
	_suggestTitle.hidden = !suggestions.count;
	if(_suggested >= (NSInteger)suggestions.count)
	{
		// The focused one is gone: back to the keyboard.
		_suggested = -1;
		if(!_inResults) [self paint:[self current] focused:YES];
	}
	for(NSUInteger i = 0; i < kMaxSuggestions; i++)
	{
		UIView *pill = _suggestRows[i];
		pill.hidden = i >= suggestions.count;
		if(!pill.hidden) [self paintSuggestion:i];
	}
}

// The client's NQ: at most n characters, "…" after when cut.
static NSString *cut(NSString *s, NSInteger n)
{
	n = MAX(0, n);
	return (NSInteger)s.length > n ? [[s substringToIndex:n] stringByAppendingString:@"\u2026"] : s;
}

// A typed suggestion's two parts as the client shows them in h characters (its AG and ADa): when the whole does not
// fit, the typed part becomes "…" if the suggestion goes on with a space, stays if it is one word, else "… " and its
// last word; then each part is cut.
static void clip(NSString *text, NSUInteger typedLength, NSInteger h, NSString **prefix, NSString **suffix)
{
	NSString *typed = [text substringToIndex:typedLength], *rest = [text substringFromIndex:typedLength];
	if((NSInteger)text.length > h)
	{
		NSArray *words = [typed componentsSeparatedByString:@" "];
		if(rest.length && [rest characterAtIndex:0] == ' ') typed = @"\u2026";
		else if(words.count > 1) typed = [@"\u2026 " stringByAppendingString:words.lastObject];
	}
	*prefix = cut(typed, h);
	*suffix = rest.length ? cut(rest, h - (NSInteger)(*prefix).length) : @"";
}

- (void)paintSuggestion:(NSInteger)i
{
	UIView *pill = _suggestRows[i];
	UILabel *l = pill.subviews[0], *icon = pill.subviews[1];
	BOOL focused = i == _suggested;
	NSString *text = _suggestions[i];
	BOOL history = _recent || [YTRecentSearches() containsObject:text];
	NSString *prefix = @"", *suffix;
	if(_recent) suffix = cut(text, 24);   // all of it unmatched
	else
	{
		NSUInteger typed = [text.lowercaseString hasPrefix:_query.lowercaseString] ? _query.length : 0;
		clip(text, typed, history ? 21 : 24, &prefix, &suffix);
	}
	UIColor *plain = focused ? RGB(33, 33, 33) : RGB(240, 240, 240);
	NSMutableAttributedString *a = [[NSMutableAttributedString alloc] initWithString:[prefix stringByAppendingString:suffix]
		attributes:@{NSFontAttributeName: l.font, NSForegroundColorAttributeName: plain}];
	if(prefix.length && !focused) [a addAttribute:NSForegroundColorAttributeName value:RGB(163, 163, 163) range:NSMakeRange(0, prefix.length)];
	l.attributedText = a;
	icon.hidden = !history;
	icon.textColor = plain;   // the CSS keeps it #f0f0f0, which on the focused white pill would not show
	CGFloat x = 15.84 + (history ? icon.bounds.size.width + 5.94 : 0);
	CGFloat width = MIN(ceil([a size].width), 515.66 - 15.82 - 15.84 - x);
	l.frame = CGRectMake(x, 6.33, width, 38);
	CGRect f = pill.frame;
	f.size.width = x + width + 15.84;
	pill.frame = f;
	pill.backgroundColor = focused ? RGB(254, 254, 254) : RGBA(0, 0, 0, 0.5);
}

- (void)focusSuggestion:(NSInteger)i
{
	NSInteger was = _suggested;
	_suggested = i;
	if(was >= 0) [self paintSuggestion:was];
	if(i >= 0) [self paintSuggestion:i];
	[self paint:[self current] focused:i < 0];
}

- (void)reset
{
	_suggested = -1;
	_suggestGeneration++;
	[_query setString:@""];
	[self showSuggestions:YTRecentSearches() recent:YES];
	[self showText];
	[self paint:[self current] focused:NO];
	_row = _col = 0;
	[self paint:[self current] focused:YES];
	[_results removeFromSuperview];
	_results = nil;
	_inResults = NO;
	_controls.alpha = 1;
	_generation++;
}

// The key nearest on screen to the current one in the row it moves to.
- (void)moveToRow:(NSInteger)row
{
	CGFloat x = CGRectGetMidX([self current].view.frame);
	NSInteger best = 0;
	NSArray *keys = _grid[row];
	for(NSInteger i = 1; i < (NSInteger)keys.count; i++)
		if(fabs(CGRectGetMidX([keys[i] view].frame) - x) < fabs(CGRectGetMidX([keys[best] view].frame) - x)) best = i;
	_row = row;
	_col = best;
}

- (void)type:(Key *)k
{
	switch(k.kind)
	{
		case KeyChar: [_query appendString:k.text]; break;
		case KeySpace: [_query appendString:@" "]; break;
		case KeyDelete: if(_query.length) [_query deleteCharactersInRange:NSMakeRange(_query.length - 1, 1)]; break;
		case KeyClear: [_query setString:@""]; break;
		case KeySearch: [self search]; break;
		case KeyNumbers: break;   // the digits page is not done
	}
	[self showText];
	if(k.kind != KeySearch && k.kind != KeyNumbers)
	{
		[self suggest];
		// The results follow the text as it is typed ("aca", then "acap", ...): searched once typing pauses
		// for 0.3 s, so a quick run of keys asks once.
		[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(search) object:nil];
		[self performSelector:@selector(search) withObject:nil afterDelay:0.3];
	}
}

- (void)search
{
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(search) object:nil];
	NSUInteger generation = ++_generation;
	if(!_query.length)
	{
		if(_inResults) [self focusResults:NO];
		[_results removeFromSuperview];
		_results = nil;
		return;
	}
	NSString *q = [_query copy];
	YTSearch(q, ^(YTShelf *found, NSError *error) {
		if(generation != _generation) return;
		[_results removeFromSuperview];
		_results = found.videos.count ? [[Shelf alloc] initWithTitle:nil videos:found.videos] : nil;
		if(!_results) return;
		[_results setContinuation:found.continuation endpoint:found.endpoint];   // more as the row's end comes up
		_results.frame = CGRectMake(0, kResultsY, 1920, 576);
		_results.live = YES;
		[self addSubview:_results];
	});
}

- (void)focusResults:(BOOL)on
{
	_inResults = on;
	if(!on) _suggested = -1;
	[self paint:[self current] focused:!on];
	_results.active = on;
	[UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
		_controls.alpha = on ? 0 : 1;
		CGRect f = _results.frame;
		f.origin.y = on ? 0 : kResultsY;
		_results.frame = f;
	} completion:nil];
}

- (BOOL)press:(RemoteButton)button
{
	if(_inResults)
	{
		switch(button)
		{
			case RemoteLeft: [_results moveBy:-1]; return YES;
			case RemoteRight: [_results moveBy:1]; return YES;
			case RemoteUp: case RemoteMenu: [self focusResults:NO]; return YES;
			case RemoteSelect:
				if(!_results.videos.count) return YES;
				YTAddRecentSearch(_query);   // kept once a result is chosen, as the 2018 client did
				if(self.onPlay) self.onPlay(_results.videos[_results.column]);
				return YES;
			default: return YES;
		}
	}
	if(_suggested >= 0)
	{
		switch(button)
		{
			case RemoteUp: if(_suggested > 0) [self focusSuggestion:_suggested - 1]; return YES;
			case RemoteDown:
				if(_suggested + 1 < (NSInteger)_suggestions.count) [self focusSuggestion:_suggested + 1];
				return YES;
			case RemoteRight: [self focusSuggestion:-1]; return YES;
			case RemoteSelect:
				// The suggestion becomes the text and is searched for.
				[_query setString:_suggestions[_suggested]];
				[self showText];
				[self search];
				[self suggest];
				return YES;
			case RemoteLeft: case RemoteMenu: return NO;
			default: return YES;
		}
	}
	Key *was = [self current];
	switch(button)
	{
		case RemoteLeft:
			if(_col == 0 && _suggestions.count) { [self focusSuggestion:0]; return YES; }
			if(_col == 0) return NO;
			_col--;
			break;
		case RemoteRight:
			if(_col + 1 >= (NSInteger)[_grid[_row] count]) return YES;
			_col++;
			break;
		case RemoteUp:
			if(_row == 0) return YES;
			[self moveToRow:_row - 1];
			break;
		case RemoteDown:
			if(_row + 1 < (NSInteger)_grid.count) { [self moveToRow:_row + 1]; break; }
			if(_results) [self focusResults:YES];
			return YES;
		case RemoteSelect:
			[self type:was];
			return YES;
		case RemoteMenu:
			return NO;
		default:
			return YES;
	}
	[self paint:was focused:NO];
	[self paint:[self current] focused:YES];
	return YES;
}

@end
