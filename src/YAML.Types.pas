{ YAML.Types.pas
  Shared types for yaml-fp: input positions, scalar styles, exceptions, a
  text buffer, parse options, and the node tree (documents, scalars,
  sequences, mappings, aliases).
}
unit YAML.Types;

{$mode objfpc}{$H+}{$J-}
{$modeswitch advancedrecords}

interface

uses
  SysUtils;

type
  { A position in the input.
    Line and Column count from 1; Column counts characters, not bytes.
    Offset counts bytes from 0 in the decoded UTF-8 text. }
  TYAMLMark = record
    Offset: SizeInt;
    Line: Integer;
    Column: Integer;
  end;

  { How a scalar is written }
  TYAMLScalarStyle = (
    yssPlain,         // value
    yssSingleQuoted,  // 'value'
    yssDoubleQuoted,  // "value"
    yssLiteral,       // |
    yssFolded,        // >
    yssAny            // the emitter picks: plain if safe, quoted if needed, | for multi-line
  );

  { Which rules turn untagged plain scalars into null, booleans and numbers }
  TYAMLSchema = (
    ysCore,      // YAML 1.2 Core: null ~ true False 12 0x1F 1.5e3 .inf ...
    ysJSON,      // JSON: null true false 12 1.5e3 only; other plain scalars are errors
    ysFailsafe   // every scalar is a string
  );

  { What a node is }
  TYAMLNodeKind = (ynkScalar, ynkSequence, ynkMapping, ynkAlias);

  { What a scalar holds, as decided by the schema or an explicit tag }
  TYAMLScalarKind = (yskNull, yskBoolean, yskInteger, yskFloat, yskString);

  { A %TAG directive }
  TYAMLTagDirective = record
    Handle: string;
    Prefix: string;
  end;
  TYAMLTagDirectives = array of TYAMLTagDirective;

  { Options for building node trees. Start from DefaultYAMLParseOptions. }
  TYAMLParseOptions = record
    { Tag resolution rules; default ysCore }
    Schema: TYAMLSchema;
    { Deepest allowed nesting of collections; default 512, 0 means no limit }
    MaxDepth: Integer;
    { Accept a mapping that repeats a key; default False }
    AllowDuplicateKeys: Boolean;
    { Lookups also search mappings merged in with '<<' keys; default True.
      The tree keeps the '<<' entries as written }
    MergeKeys: Boolean;
    { Largest input accepted, in bytes; default 0, no limit. Set it when the
      input comes from outside: files and streams are checked before reading }
    MaxInputBytes: Int64;
  end;

  { Options for writing YAML. Start from DefaultYAMLEmitOptions. }
  TYAMLEmitOptions = record
    { Spaces per nesting level, 2 to 9; default 2 }
    Indent: Integer;
    { Long plain and quoted scalars are folded at spaces past this column;
      default 80, 0 means never fold }
    LineWidth: Integer;
    { Indent a sequence under a mapping key ('key:' then '  - item');
      default True. False gives '- item' at the key's column }
    IndentSequences: Boolean;
    { Keep each node's scalar style and flow/block style; default True.
      False writes block collections and the plainest scalar style that fits }
    PreserveStyle: Boolean;
    { The schema readers will use: plain scalars it would read as another type
      are quoted; default ysCore }
    Schema: TYAMLSchema;
  end;

  { Growable UTF-8 text buffer used by the reader and scanner.
    Call Clear before first use. Never copy a buffer: pass it by var. }
  TYAMLTextBuffer = record
  private
    FData: string;
    FLength: SizeInt;
    procedure Grow(AExtra: SizeInt);
  public
    { Empties the buffer }
    procedure Clear;
    { Appends one byte }
    procedure Add(AChar: Char); overload;
    { Appends a string }
    procedure Add(const AText: string); overload;
    { Appends ACount bytes of ASource starting at the 1-based index AStart }
    procedure AddBytes(const ASource: string; AStart, ACount: SizeInt);
    { Appends a Unicode code point encoded as UTF-8 }
    procedure AddCodePoint(ACodePoint: Cardinal);
    { Drops everything after the first ALength bytes }
    procedure Truncate(ALength: SizeInt);
    { True when nothing has been added since Clear }
    function IsEmpty: Boolean; inline;
    { The buffer contents }
    function Text: string;
    { Number of bytes stored }
    property Length: SizeInt read FLength;
  end;

  { Base class of every yaml-fp exception.
    Also raised when a typed accessor meets a value of another type. }
  EYAMLException = class(Exception);

  { Raised for input that is not valid YAML.
    The message ends with the position, e.g.
    'mapping values are not allowed here at line 3, column 7';
    Snippet shows the line with a caret under the problem. }
  EYAMLParserException = class(EYAMLException)
  private
    FReason: string;
    FMark: TYAMLMark;
    FSnippet: string;
  public
    { @param AReason What is wrong, without the position
      @param AMark Where the problem was found
      @param ASnippet The source line and a caret, as YAMLSnippet makes them }
    constructor Create(const AReason: string; const AMark: TYAMLMark; const ASnippet: string = '');
    { The source line and a caret under the problem, e.g.
        3 | port: 80: 81
          |         ^
      Lines are separated by LineEnding; '' for malformed input bytes }
    property Snippet: string read FSnippet write FSnippet;
    { What is wrong, without the position }
    property Reason: string read FReason;
    { Where the problem was found }
    property Mark: TYAMLMark read FMark;
    { 1-based line of the problem }
    property Line: Integer read FMark.Line;
    { 1-based column of the problem }
    property Column: Integer read FMark.Column;
  end;

  { Raised when a node tree or event stream cannot be written as YAML }
  EYAMLEmitterException = class(EYAMLException);

  TYAMLScalar = class;
  TYAMLSequence = class;
  TYAMLMapping = class;
  TYAMLDocument = class;

  { Base class of all nodes.
    Collections own their children: freeing a node frees everything below it.
    Accessors on a TYAMLAlias act on its target, so prefer AsMapping and
    AsSequence over `is` checks. }
  TYAMLNode = class
  private
    FTag: string;
    FAnchor: string;
    FMark: TYAMLMark;
  protected
    function GetKind: TYAMLNodeKind; virtual; abstract;
    function GetAsString: string; virtual;
    function GetAsInteger: Int64; virtual;
    function GetAsFloat: Double; virtual;
    function GetAsBoolean: Boolean; virtual;
    function GetAsScalar: TYAMLScalar; virtual;
    function GetAsSequence: TYAMLSequence; virtual;
    function GetAsMapping: TYAMLMapping; virtual;
    function GetAsDateTime: TDateTime;
    { 'a string', 'an integer', 'a mapping', ... }
    function KindName: string; virtual;
    { Builds the exception for a failed conversion }
    function ConversionError(const AExpected: string): EYAMLException;
    { ' at line L, column C', or '' for nodes built in code }
    function PositionText: string;
  public
    { The node itself, or the target of an alias. Never returns an alias }
    function Resolved: TYAMLNode; virtual;
    { The tag that applies: the explicit tag, or the tag the schema chose,
      e.g. 'tag:yaml.org,2002:int' }
    function ResolvedTag: string; virtual;
    { True for a null scalar (~, null, or an empty value) }
    function IsNull: Boolean; virtual;

    { Finds a node by a path of mapping keys (strings) and sequence indexes (integers).
      An integer step into a mapping looks up the key with that text.
      @param APath The steps, e.g. ['servers', 0, 'port']; [] returns the node itself
      @returns The node found, never an alias; nil when any step is missing }
    function FindPath(const APath: array of const): TYAMLNode;
    { Looks up a scalar's text
      @param APath The steps to the value
      @param ADefault Returned when the value is missing or null
      @returns The scalar text
      @raises EYAMLException if the value is a sequence or mapping }
    function GetString(const APath: array of const; const ADefault: string = ''): string;
    { Looks up an integer
      @param APath The steps to the value
      @param ADefault Returned when the value is missing or null
      @returns The integer
      @raises EYAMLException if the value is not an integer or is out of Int64 range }
    function GetInteger(const APath: array of const; ADefault: Int64 = 0): Int64;
    { Looks up a float; integers are accepted
      @param APath The steps to the value
      @param ADefault Returned when the value is missing or null
      @returns The number
      @raises EYAMLException if the value is not a number }
    function GetFloat(const APath: array of const; ADefault: Double = 0): Double;
    { Looks up a boolean
      @param APath The steps to the value
      @param ADefault Returned when the value is missing or null
      @returns The boolean
      @raises EYAMLException if the value is not a boolean }
    function GetBoolean(const APath: array of const; ADefault: Boolean = False): Boolean;
    { Looks up a sequence
      @param APath The steps to the value
      @returns The sequence, or nil when missing or not a sequence }
    function GetSequence(const APath: array of const): TYAMLSequence;
    { Looks up a mapping
      @param APath The steps to the value
      @returns The mapping, or nil when missing or not a mapping }
    function GetMapping(const APath: array of const): TYAMLMapping;
    { Looks up a scalar's text without raising
      @param APath The steps to the value
      @param AValue Receives the text; '' on failure
      @returns False when the value is missing, null, a sequence or a mapping }
    function TryGetString(const APath: array of const; out AValue: string): Boolean;
    { Looks up an integer without raising
      @returns False when the value is missing, null, not an integer or out of Int64 range }
    function TryGetInteger(const APath: array of const; out AValue: Int64): Boolean;
    { Looks up a number without raising; integers are accepted
      @returns False when the value is missing, null or not a number }
    function TryGetFloat(const APath: array of const; out AValue: Double): Boolean;
    { Looks up a boolean without raising
      @returns False when the value is missing, null or not a boolean }
    function TryGetBoolean(const APath: array of const; out AValue: Boolean): Boolean;
    { Looks up a timestamp (2001-12-14, 2001-12-14T21:59:43Z)
      @param APath The steps to the value
      @param ADefault Returned when the value is missing or null
      @returns The time in UTC
      @raises EYAMLException if the value is not a timestamp }
    function GetDateTime(const APath: array of const; ADefault: TDateTime = 0): TDateTime;
    { Looks up a timestamp without raising
      @returns False when the value is missing, null or not a timestamp }
    function TryGetDateTime(const APath: array of const; out AValue: TDateTime): Boolean;

    { Node type; ynkAlias for aliases }
    property Kind: TYAMLNodeKind read GetKind;
    { Explicit tag in full form ('tag:yaml.org,2002:str', '!local', '!' for the
      non-specific tag), or '' when the node has no tag }
    property Tag: string read FTag write FTag;
    { Anchor name without '&', or '' }
    property Anchor: string read FAnchor write FAnchor;
    { Where the node starts in the input; Line 0 for nodes built in code }
    property Mark: TYAMLMark read FMark write FMark;
    { Mark.Line: 1-based line, 0 for nodes built in code }
    property Line: Integer read FMark.Line;
    { Mark.Column: 1-based column, counted in characters }
    property Column: Integer read FMark.Column;
    { Scalar text; '' for null.
      @raises EYAMLException for sequences and mappings }
    property AsString: string read GetAsString;
    { @raises EYAMLException unless the node is an integer in Int64 range }
    property AsInteger: Int64 read GetAsInteger;
    { Integers widen to floats. .inf, -.inf and .nan are supported.
      @raises EYAMLException unless the node is a number }
    property AsFloat: Double read GetAsFloat;
    { @raises EYAMLException unless the node is a boolean }
    property AsBoolean: Boolean read GetAsBoolean;
    { @raises EYAMLException unless the node is a scalar }
    property AsScalar: TYAMLScalar read GetAsScalar;
    { @raises EYAMLException unless the node is a sequence }
    property AsSequence: TYAMLSequence read GetAsSequence;
    { @raises EYAMLException unless the node is a mapping }
    property AsMapping: TYAMLMapping read GetAsMapping;
    { The scalar as a timestamp (2001-12-14, 2001-12-14T21:59:43.1Z), in UTC
      @raises EYAMLException if the node is not a timestamp }
    property AsDateTime: TDateTime read GetAsDateTime;
  end;

  { A scalar: text plus the kind the schema or tag gave it }
  TYAMLScalar = class(TYAMLNode)
  private
    FValue: string;
    FScalarKind: TYAMLScalarKind;
    FStyle: TYAMLScalarStyle;
  protected
    function GetKind: TYAMLNodeKind; override;
    function GetAsString: string; override;
    function GetAsInteger: Int64; override;
    function GetAsFloat: Double; override;
    function GetAsBoolean: Boolean; override;
    function GetAsScalar: TYAMLScalar; override;
    function KindName: string; override;
  public
    { @param AValue The text
      @param AScalarKind What the text holds
      @param AStyle How to write it }
    constructor Create(const AValue: string; AScalarKind: TYAMLScalarKind = yskString;
      AStyle: TYAMLScalarStyle = yssAny);
    function ResolvedTag: string; override;
    function IsNull: Boolean; override;
    { The text as parsed, e.g. '0x1F', '~', 'hello' }
    property Value: string read FValue write FValue;
    { What the text holds: null, boolean, integer, float or string. Set by the
      schema when parsed; the As* accessors check it }
    property ScalarKind: TYAMLScalarKind read FScalarKind write FScalarKind;
    { How the scalar was written (plain, quoted, | or >); yssAny lets the
      emitter choose }
    property Style: TYAMLScalarStyle read FStyle write FStyle;
  end;

  { for..in over a sequence }
  TYAMLSequenceEnumerator = record
  private
    FSequence: TYAMLSequence;
    FIndex: Integer;
    function GetCurrent: TYAMLNode;
  public
    function MoveNext: Boolean;
    property Current: TYAMLNode read GetCurrent;
  end;

  { An ordered list of nodes }
  TYAMLSequence = class(TYAMLNode)
  private
    FItems: array of TYAMLNode;
    FCount: Integer;
    FFlow: Boolean;
    function GetItem(AIndex: Integer): TYAMLNode;
    procedure CheckIndex(AIndex: Integer);
  protected
    function GetKind: TYAMLNodeKind; override;
    function GetAsSequence: TYAMLSequence; override;
    function KindName: string; override;
  public
    destructor Destroy; override;
    function ResolvedTag: string; override;
    { Appends a node; the sequence owns it, also when this raises
      @param ANode The node to add
      @returns Its index
      @raises EYAMLException if ANode is nil }
    function Add(ANode: TYAMLNode): Integer;
    { Inserts a node; the sequence owns it, also when this raises
      @param AIndex Position from 0 to Count
      @param ANode The node to insert
      @raises EYAMLException if ANode is nil or AIndex is out of range }
    procedure Insert(AIndex: Integer; ANode: TYAMLNode);
    { Removes and frees the node at AIndex
      @raises EYAMLException if AIndex is out of range }
    procedure Delete(AIndex: Integer);
    { Removes and frees every node }
    procedure Clear;
    { for Item in Sequence, in order }
    function GetEnumerator: TYAMLSequenceEnumerator;
    { Number of items }
    property Count: Integer read FCount;
    { @raises EYAMLException if AIndex is out of range }
    property Items[AIndex: Integer]: TYAMLNode read GetItem; default;
    { Written in flow style, [a, b], rather than as a block list }
    property Flow: Boolean read FFlow write FFlow;
  end;

  { One mapping entry. Key is the key's text, or '' when the key is a collection }
  TYAMLPair = record
    Key: string;
    KeyNode: TYAMLNode;
    Value: TYAMLNode;
  end;

  { for..in over a mapping }
  TYAMLMappingEnumerator = record
  private
    FMapping: TYAMLMapping;
    FIndex: Integer;
    function GetCurrent: TYAMLPair;
  public
    function MoveNext: Boolean;
    property Current: TYAMLPair read GetCurrent;
  end;

  { An ordered set of key/value pairs. Keys may be any node }
  TYAMLMapping = class(TYAMLNode)
  private
    FKeys: array of TYAMLNode;
    FValues: array of TYAMLNode;
    FCount: Integer;
    FFlow: Boolean;
    FMergeKeys: Boolean;
    type
      TMappingArray = array of TYAMLMapping;
    function GetKey(AIndex: Integer): TYAMLNode;
    function GetValue(AIndex: Integer): TYAMLNode;
    function GetKeyText(AIndex: Integer): string;
    function FindMerged(const AKey: string; var AVisited: TMappingArray;
      var AVisitedCount: Integer): TYAMLNode;
    procedure CheckIndex(AIndex: Integer);
  protected
    function GetKind: TYAMLNodeKind; override;
    function GetAsMapping: TYAMLMapping; override;
    function KindName: string; override;
  public
    destructor Destroy; override;
    function ResolvedTag: string; override;
    { Adds a pair with a string key; the mapping owns AValue, also when this raises
      @param AKey The key text
      @param AValue The value
      @raises EYAMLException if AKey is already present or AValue is nil }
    procedure Add(const AKey: string; AValue: TYAMLNode); overload;
    { Adds a pair; the mapping owns both nodes, also when this raises
      @param AKey The key node
      @param AValue The value node
      @raises EYAMLException if a scalar key with the same text is present, or a node is nil }
    procedure Add(AKey, AValue: TYAMLNode); overload;
    { Adds a pair without checking for a duplicate key; the mapping owns both nodes.
      Meant for loaders; Add is the safe choice
      @raises EYAMLException if a node is nil }
    procedure Append(AKey, AValue: TYAMLNode);
    { @returns The index of the first scalar key with this text, or -1 }
    function IndexOf(const AKey: string): Integer;
    { Looks up a value by key text. When MergeKeys is set and the key is not
      here, the mappings merged in with '<<' are searched, nearest first
      @returns The value (possibly an alias), or nil }
    function Find(const AKey: string): TYAMLNode;
    { @returns True when Find finds the key }
    function Contains(const AKey: string): Boolean;
    { Removes and frees the pair at AIndex
      @raises EYAMLException if AIndex is out of range }
    procedure Delete(AIndex: Integer);
    { Removes and frees the pair with this key
      @returns False if the key was not present }
    function Remove(const AKey: string): Boolean;
    { Removes and frees every pair }
    procedure Clear;
    { for Pair in Mapping, in insertion order. Merged keys are not listed }
    function GetEnumerator: TYAMLMappingEnumerator;
    { Number of pairs written in this mapping }
    property Count: Integer read FCount;
    { Key node at AIndex
      @raises EYAMLException if AIndex is out of range }
    property Keys[AIndex: Integer]: TYAMLNode read GetKey;
    { Value node at AIndex
      @raises EYAMLException if AIndex is out of range }
    property Values[AIndex: Integer]: TYAMLNode read GetValue;
    { Text of the key at AIndex, or '' when the key is a collection }
    property KeyText[AIndex: Integer]: string read GetKeyText;
    { Find follows '<<' merge keys. Set when a '<<' key is added; the parser
      clears it when TYAMLParseOptions.MergeKeys is False }
    property MergeKeys: Boolean read FMergeKeys write FMergeKeys;
    { Written in flow style, with braces, rather than as a block mapping }
    property Flow: Boolean read FFlow write FFlow;
  end;

  { A reference to an anchored node (*name). Does not own its target }
  TYAMLAlias = class(TYAMLNode)
  private
    FName: string;
    FTarget: TYAMLNode;
  protected
    function GetKind: TYAMLNodeKind; override;
    function GetAsString: string; override;
    function GetAsInteger: Int64; override;
    function GetAsFloat: Double; override;
    function GetAsBoolean: Boolean; override;
    function GetAsScalar: TYAMLScalar; override;
    function GetAsSequence: TYAMLSequence; override;
    function GetAsMapping: TYAMLMapping; override;
    function KindName: string; override;
  public
    { @param AName The anchor name without '*'
      @param ATarget The anchored node; not owned, must not be an alias
      @raises EYAMLException if ATarget is nil }
    constructor Create(const AName: string; ATarget: TYAMLNode);
    function Resolved: TYAMLNode; override;
    function ResolvedTag: string; override;
    function IsNull: Boolean; override;
    { The anchor name the alias refers to }
    property Name: string read FName;
    { The anchored node }
    property Target: TYAMLNode read FTarget;
  end;

  { One YAML document. Owns its root node }
  TYAMLDocument = class
  private
    FRoot: TYAMLNode;
    FVersionMajor: Integer;
    FVersionMinor: Integer;
    FTagDirectives: TYAMLTagDirectives;
    FExplicitStart: Boolean;
    FExplicitEnd: Boolean;
    procedure SetRoot(AValue: TYAMLNode);
  public
    { @param ARoot The root node, owned by the document; may be nil }
    constructor Create(ARoot: TYAMLNode = nil);
    destructor Destroy; override;
    { Same as TYAMLNode.FindPath on the root; nil when there is no root }
    function FindPath(const APath: array of const): TYAMLNode;
    { Same as TYAMLNode.GetString on the root }
    function GetString(const APath: array of const; const ADefault: string = ''): string;
    { Same as TYAMLNode.GetInteger on the root }
    function GetInteger(const APath: array of const; ADefault: Int64 = 0): Int64;
    { Same as TYAMLNode.GetFloat on the root }
    function GetFloat(const APath: array of const; ADefault: Double = 0): Double;
    { Same as TYAMLNode.GetBoolean on the root }
    function GetBoolean(const APath: array of const; ADefault: Boolean = False): Boolean;
    { Same as TYAMLNode.GetSequence on the root }
    function GetSequence(const APath: array of const): TYAMLSequence;
    { Same as TYAMLNode.GetMapping on the root }
    function GetMapping(const APath: array of const): TYAMLMapping;
    { Same as TYAMLNode.TryGetString on the root; False when there is no root }
    function TryGetString(const APath: array of const; out AValue: string): Boolean;
    { Same as TYAMLNode.TryGetInteger on the root; False when there is no root }
    function TryGetInteger(const APath: array of const; out AValue: Int64): Boolean;
    { Same as TYAMLNode.TryGetFloat on the root; False when there is no root }
    function TryGetFloat(const APath: array of const; out AValue: Double): Boolean;
    { Same as TYAMLNode.TryGetBoolean on the root; False when there is no root }
    function TryGetBoolean(const APath: array of const; out AValue: Boolean): Boolean;
    { Same as TYAMLNode.GetDateTime on the root }
    function GetDateTime(const APath: array of const; ADefault: TDateTime = 0): TDateTime;
    { Same as TYAMLNode.TryGetDateTime on the root; False when there is no root }
    function TryGetDateTime(const APath: array of const; out AValue: TDateTime): Boolean;
    { The root node; assigning frees the previous root }
    property Root: TYAMLNode read FRoot write SetRoot;
    { %YAML major version; 0 when the document had no %YAML directive }
    property VersionMajor: Integer read FVersionMajor write FVersionMajor;
    { %YAML minor version; 0 when the document had no %YAML directive }
    property VersionMinor: Integer read FVersionMinor write FVersionMinor;
    { %TAG directives written in the document }
    property TagDirectives: TYAMLTagDirectives read FTagDirectives write FTagDirectives;
    { The document started with '---' }
    property ExplicitStart: Boolean read FExplicitStart write FExplicitStart;
    { The document ended with '...' }
    property ExplicitEnd: Boolean read FExplicitEnd write FExplicitEnd;
  end;

  TYAMLStream = class;

  { for..in over a stream's documents }
  TYAMLStreamEnumerator = record
  private
    FStream: TYAMLStream;
    FIndex: Integer;
    function GetCurrent: TYAMLDocument;
  public
    function MoveNext: Boolean;
    property Current: TYAMLDocument read GetCurrent;
  end;

  { The documents of a multi-document input. Owns them }
  TYAMLStream = class
  private
    FDocuments: array of TYAMLDocument;
    FCount: Integer;
    function GetDocument(AIndex: Integer): TYAMLDocument;
  public
    destructor Destroy; override;
    { Appends a document; the stream owns it
      @returns Its index }
    function Add(ADocument: TYAMLDocument): Integer;
    { Removes a document without freeing it; the caller owns it
      @raises EYAMLException if AIndex is out of range }
    function Extract(AIndex: Integer): TYAMLDocument;
    { for Doc in Stream, in input order }
    function GetEnumerator: TYAMLStreamEnumerator;
    { Number of documents }
    property Count: Integer read FCount;
    { @raises EYAMLException if AIndex is out of range }
    property Documents[AIndex: Integer]: TYAMLDocument read GetDocument; default;
  end;

const
  { Prefix of the YAML 1.2 standard tags }
  YAMLTagPrefix = 'tag:yaml.org,2002:';
  YAMLTagNull = 'tag:yaml.org,2002:null';
  YAMLTagBool = 'tag:yaml.org,2002:bool';
  YAMLTagInt = 'tag:yaml.org,2002:int';
  YAMLTagFloat = 'tag:yaml.org,2002:float';
  YAMLTagStr = 'tag:yaml.org,2002:str';
  YAMLTagSeq = 'tag:yaml.org,2002:seq';
  YAMLTagMap = 'tag:yaml.org,2002:map';
  { Default for TYAMLParseOptions.MaxDepth }
  YAMLDefaultMaxDepth = 512;

{ Builds a TYAMLMark
  @param ALine 1-based line
  @param AColumn 1-based column
  @param AOffset 0-based byte offset
  @returns The position record }
function YAMLMark(ALine, AColumn: Integer; AOffset: SizeInt = 0): TYAMLMark;

{ The default parse options: Core schema, MaxDepth 512, no duplicate keys
  @returns The options record }
function DefaultYAMLParseOptions: TYAMLParseOptions;

{ The default emit options: indent 2, line width 80, indented sequences, styles preserved
  @returns The options record }
function DefaultYAMLEmitOptions: TYAMLEmitOptions;

{ Formats a lookup path for messages, e.g. 'servers[0].port'
  @param APath Keys and indexes as passed to FindPath
  @returns The path text }
function YAMLPathToText(const APath: array of const): string;

{ True for a '<<' merge key: plain and untagged, or tagged !!merge
  @param AKey A mapping key (aliases are followed) }
function IsYAMLMergeKey(AKey: TYAMLNode): Boolean;

{ Shows where a problem is: the source line and a caret under the column
  @param AText The decoded UTF-8 text the mark points into
  @param AMark The position
  @returns Two lines separated by LineEnding, or '' when the mark is outside AText }
function YAMLSnippet(const AText: string; const AMark: TYAMLMark): string;

{ Builders. Each returns a new node that the caller owns until it is added
  to a collection or set as a document root. }

{ @returns A string scalar; the emitter writes it plain when safe, quoted when needed }
function YAMLString(const AValue: string): TYAMLScalar;
{ @returns An integer scalar }
function YAMLInteger(AValue: Int64): TYAMLScalar;
{ @returns A float scalar with the shortest text that reads back exactly: 1.5, 1e-07, .inf }
function YAMLFloat(AValue: Double): TYAMLScalar;
{ @returns A boolean scalar: true or false }
function YAMLBoolean(AValue: Boolean): TYAMLScalar;
{ @returns A null scalar, written as null }
function YAMLNull: TYAMLScalar;
{ @param AValue A time in UTC
  @returns A timestamp scalar: 2001-12-14T21:59:43Z, or the date alone at midnight }
function YAMLDateTime(AValue: TDateTime): TYAMLScalar;
{ Builds a sequence from Pascal values and nodes
  @param AItems Strings, integers, floats, booleans, nil (null) and nodes: [80, 'web', YAMLNull]
  @returns The sequence; it owns the nodes passed in
  @raises EYAMLException on a value of another type; the nodes passed in are freed }
function YAMLSequence(const AItems: array of const): TYAMLSequence;
{ Builds a mapping from keys and values in turn
  @param APairs Key, value, key, value...: ['host', 'localhost', 'port', 8080]
  @returns The mapping; it owns the nodes passed in
  @raises EYAMLException on an odd count, a repeated key or a value of another type;
    the nodes passed in are freed }
function YAMLMapping(const APairs: array of const): TYAMLMapping;

implementation

uses
  YAML.Resolver;

{ TYAMLTextBuffer }

procedure TYAMLTextBuffer.Grow(AExtra: SizeInt);
var
  NewSize: SizeInt;
begin
  if FLength + AExtra <= System.Length(FData) then
    Exit;
  NewSize := System.Length(FData) * 2;
  if NewSize < 64 then
    NewSize := 64;
  if NewSize < FLength + AExtra then
    NewSize := FLength + AExtra;
  SetLength(FData, NewSize);
end;

procedure TYAMLTextBuffer.Clear;
begin
  FLength := 0;
end;

procedure TYAMLTextBuffer.Add(AChar: Char);
begin
  Grow(1);
  Inc(FLength);
  FData[FLength] := AChar;
end;

procedure TYAMLTextBuffer.Add(const AText: string);
begin
  AddBytes(AText, 1, System.Length(AText));
end;

procedure TYAMLTextBuffer.AddBytes(const ASource: string; AStart, ACount: SizeInt);
begin
  if ACount <= 0 then
    Exit;
  Grow(ACount);
  Move(ASource[AStart], FData[FLength + 1], ACount);
  Inc(FLength, ACount);
end;

procedure TYAMLTextBuffer.AddCodePoint(ACodePoint: Cardinal);
begin
  if ACodePoint < $80 then
    Add(Chr(ACodePoint))
  else if ACodePoint < $800 then
  begin
    Add(Chr($C0 or (ACodePoint shr 6)));
    Add(Chr($80 or (ACodePoint and $3F)));
  end
  else if ACodePoint < $10000 then
  begin
    Add(Chr($E0 or (ACodePoint shr 12)));
    Add(Chr($80 or ((ACodePoint shr 6) and $3F)));
    Add(Chr($80 or (ACodePoint and $3F)));
  end
  else
  begin
    Add(Chr($F0 or (ACodePoint shr 18)));
    Add(Chr($80 or ((ACodePoint shr 12) and $3F)));
    Add(Chr($80 or ((ACodePoint shr 6) and $3F)));
    Add(Chr($80 or (ACodePoint and $3F)));
  end;
end;

procedure TYAMLTextBuffer.Truncate(ALength: SizeInt);
begin
  if (ALength >= 0) and (ALength < FLength) then
    FLength := ALength;
end;

function TYAMLTextBuffer.IsEmpty: Boolean;
begin
  Result := FLength = 0;
end;

function TYAMLTextBuffer.Text: string;
begin
  Result := Copy(FData, 1, FLength);
end;

{ Routines }

function YAMLMark(ALine, AColumn: Integer; AOffset: SizeInt): TYAMLMark;
begin
  Result.Offset := AOffset;
  Result.Line := ALine;
  Result.Column := AColumn;
end;

function DefaultYAMLParseOptions: TYAMLParseOptions;
begin
  Result := Default(TYAMLParseOptions);
  Result.Schema := ysCore;
  Result.MaxDepth := YAMLDefaultMaxDepth;
  Result.AllowDuplicateKeys := False;
  Result.MergeKeys := True;
  Result.MaxInputBytes := 0;
end;

function DefaultYAMLEmitOptions: TYAMLEmitOptions;
begin
  Result := Default(TYAMLEmitOptions);
  Result.Indent := 2;
  Result.LineWidth := 80;
  Result.IndentSequences := True;
  Result.PreserveStyle := True;
  Result.Schema := ysCore;
end;

{ Reads a path step as an index; False when the step is not an integer }
function PathIndex(const AStep: TVarRec; out AIndex: Int64): Boolean;
begin
  Result := True;
  case AStep.VType of
    vtInteger: AIndex := AStep.VInteger;
    vtInt64: AIndex := AStep.VInt64^;
    vtQWord:
      if AStep.VQWord^ > QWord(High(Int64)) then
        AIndex := High(Int64)
      else
        AIndex := Int64(AStep.VQWord^);
  else
    Result := False;
  end;
end;

{ Reads a path step as a key; raises for unsupported step types }
function PathKey(const AStep: TVarRec): string;
begin
  case AStep.VType of
    vtAnsiString: Result := AnsiString(AStep.VAnsiString);
    vtString: Result := AStep.VString^;
    vtChar: Result := AStep.VChar;
    vtPChar: Result := AnsiString(AStep.VPChar);
    vtUnicodeString: Result := UTF8Encode(UnicodeString(AStep.VUnicodeString));
    vtWideString: Result := UTF8Encode(WideString(AStep.VWideString));
    vtWideChar: Result := UTF8Encode(UnicodeString(AStep.VWideChar));
  else
    raise EYAMLException.Create('path steps must be strings or integers');
  end;
end;

function YAMLPathToText(const APath: array of const): string;
var
  I: Integer;
  Index: Int64;
begin
  Result := '';
  for I := 0 to High(APath) do
    if PathIndex(APath[I], Index) then
      Result := Result + '[' + IntToStr(Index) + ']'
    else
    begin
      if Result <> '' then
        Result := Result + '.';
      Result := Result + PathKey(APath[I]);
    end;
  if Result = '' then
    Result := '(root)';
end;

constructor EYAMLParserException.Create(const AReason: string; const AMark: TYAMLMark;
  const ASnippet: string);
begin
  inherited CreateFmt('%s at line %d, column %d', [AReason, AMark.Line, AMark.Column]);
  FReason := AReason;
  FMark := AMark;
  FSnippet := ASnippet;
end;

function YAMLSnippet(const AText: string; const AMark: TYAMLMark): string;
const
  Before = 40;  // characters kept before the caret on a long line
  Width = 100;  // bytes shown at most
var
  LineStart, LineEnd, Start, Stop, I: SizeInt;
  Gutter, Pad, Head, Tail: string;
begin
  if (AMark.Line <= 0) or (AMark.Offset < 0) or (AMark.Offset > Length(AText)) then
    Exit('');
  { The line around the offset; offsets are 0-based }
  LineStart := AMark.Offset;
  while (LineStart > 0) and not (AText[LineStart] in [#10, #13]) do
    Dec(LineStart);
  LineEnd := AMark.Offset;
  while (LineEnd < Length(AText)) and not (AText[LineEnd + 1] in [#10, #13]) do
    Inc(LineEnd);

  { A window on long lines, cut at character boundaries }
  Start := LineStart;
  Head := '';
  if AMark.Column > Before + 20 then
  begin
    Start := AMark.Offset - Before;
    while (Start < AMark.Offset) and ((Ord(AText[Start + 1]) and $C0) = $80) do
      Inc(Start);
    Head := '...';
  end;
  Stop := LineEnd;
  Tail := '';
  if Stop - Start > Width then
  begin
    Stop := Start + Width;
    if Stop < AMark.Offset then
      Stop := AMark.Offset;
    while (Stop < LineEnd) and ((Ord(AText[Stop + 1]) and $C0) = $80) do
      Inc(Stop);
    if Stop < LineEnd then
      Tail := '...';
  end;

  { The caret line repeats tabs so the caret lines up }
  Pad := StringOfChar(' ', Length(Head));
  for I := Start + 1 to AMark.Offset do
    if AText[I] = #9 then
      Pad := Pad + #9
    else if (Ord(AText[I]) and $C0) <> $80 then
      Pad := Pad + ' ';

  Gutter := IntToStr(AMark.Line);
  Result := ' ' + Gutter + ' | ' + Head + Copy(AText, Start + 1, Stop - Start) + Tail + LineEnding +
    ' ' + StringOfChar(' ', Length(Gutter)) + ' | ' + Pad + '^';
end;

function IsYAMLMergeKey(AKey: TYAMLNode): Boolean;
var
  Key: TYAMLNode;
begin
  Key := AKey.Resolved;
  Result := (Key is TYAMLScalar) and (TYAMLScalar(Key).Value = '<<') and
    ((Key.Tag = YAMLTagPrefix + 'merge') or
     ((Key.Tag = '') and (TYAMLScalar(Key).Style in [yssPlain, yssAny])));
end;

{ TYAMLNode }

function TYAMLNode.PositionText: string;
begin
  if FMark.Line > 0 then
    Result := Format(' at line %d, column %d', [FMark.Line, FMark.Column])
  else
    Result := '';
end;

function TYAMLNode.KindName: string;
begin
  Result := 'a node';
end;

function TYAMLNode.ConversionError(const AExpected: string): EYAMLException;
begin
  Result := EYAMLException.CreateFmt('expected %s, found %s%s', [AExpected, KindName, PositionText]);
end;

function TYAMLNode.GetAsString: string;
begin
  Result := '';
  raise ConversionError('a scalar');
end;

function TYAMLNode.GetAsInteger: Int64;
begin
  Result := 0;
  raise ConversionError('an integer');
end;

function TYAMLNode.GetAsFloat: Double;
begin
  Result := 0;
  raise ConversionError('a number');
end;

function TYAMLNode.GetAsBoolean: Boolean;
begin
  Result := False;
  raise ConversionError('a boolean');
end;

function TYAMLNode.GetAsScalar: TYAMLScalar;
begin
  Result := nil;
  raise ConversionError('a scalar');
end;

function TYAMLNode.GetAsSequence: TYAMLSequence;
begin
  Result := nil;
  raise ConversionError('a sequence');
end;

function TYAMLNode.GetAsMapping: TYAMLMapping;
begin
  Result := nil;
  raise ConversionError('a mapping');
end;

function TYAMLNode.Resolved: TYAMLNode;
begin
  Result := Self;
end;

function TYAMLNode.ResolvedTag: string;
begin
  Result := FTag;
end;

function TYAMLNode.IsNull: Boolean;
begin
  Result := False;
end;

function TYAMLNode.FindPath(const APath: array of const): TYAMLNode;
var
  I: Integer;
  Index: Int64;
begin
  Result := Resolved;
  for I := 0 to High(APath) do
  begin
    if PathIndex(APath[I], Index) then
    begin
      if Result is TYAMLSequence then
      begin
        if (Index < 0) or (Index >= TYAMLSequence(Result).Count) then
          Exit(nil);
        Result := TYAMLSequence(Result).Items[Index];
      end
      else if Result is TYAMLMapping then
        Result := TYAMLMapping(Result).Find(IntToStr(Index))
      else
        Exit(nil);
    end
    else if Result is TYAMLMapping then
      Result := TYAMLMapping(Result).Find(PathKey(APath[I]))
    else
    begin
      PathKey(APath[I]);  // reject unsupported step types even when not reached
      Exit(nil);
    end;
    if Result = nil then
      Exit;
    Result := Result.Resolved;
  end;
end;

{ Re-raises a conversion error with the lookup path in front }
procedure RaiseWithPath(E: Exception; const APath: array of const);
begin
  raise EYAMLException.CreateFmt('%s: %s', [YAMLPathToText(APath), E.Message]);
end;

function TYAMLNode.GetString(const APath: array of const; const ADefault: string): string;
var
  Node: TYAMLNode;
begin
  Node := FindPath(APath);
  if (Node = nil) or Node.IsNull then
    Exit(ADefault);
  try
    Result := Node.AsString;
  except
    on E: EYAMLException do
      RaiseWithPath(E, APath);
  end;
end;

function TYAMLNode.GetInteger(const APath: array of const; ADefault: Int64): Int64;
var
  Node: TYAMLNode;
begin
  Node := FindPath(APath);
  if (Node = nil) or Node.IsNull then
    Exit(ADefault);
  try
    Result := Node.AsInteger;
  except
    on E: EYAMLException do
      RaiseWithPath(E, APath);
  end;
end;

function TYAMLNode.GetFloat(const APath: array of const; ADefault: Double): Double;
var
  Node: TYAMLNode;
begin
  Node := FindPath(APath);
  if (Node = nil) or Node.IsNull then
    Exit(ADefault);
  try
    Result := Node.AsFloat;
  except
    on E: EYAMLException do
      RaiseWithPath(E, APath);
  end;
end;

function TYAMLNode.GetBoolean(const APath: array of const; ADefault: Boolean): Boolean;
var
  Node: TYAMLNode;
begin
  Node := FindPath(APath);
  if (Node = nil) or Node.IsNull then
    Exit(ADefault);
  try
    Result := Node.AsBoolean;
  except
    on E: EYAMLException do
      RaiseWithPath(E, APath);
  end;
end;

function TYAMLNode.GetSequence(const APath: array of const): TYAMLSequence;
var
  Node: TYAMLNode;
begin
  Node := FindPath(APath);
  if Node is TYAMLSequence then
    Result := TYAMLSequence(Node)
  else
    Result := nil;
end;

function TYAMLNode.GetMapping(const APath: array of const): TYAMLMapping;
var
  Node: TYAMLNode;
begin
  Node := FindPath(APath);
  if Node is TYAMLMapping then
    Result := TYAMLMapping(Node)
  else
    Result := nil;
end;

{ The non-null scalar at the path, or nil }
function ScalarAt(ANode: TYAMLNode; const APath: array of const): TYAMLScalar;
var
  Node: TYAMLNode;
begin
  Node := ANode.FindPath(APath);
  if (Node is TYAMLScalar) and not Node.IsNull then
    Result := TYAMLScalar(Node)
  else
    Result := nil;
end;

function TYAMLNode.TryGetString(const APath: array of const; out AValue: string): Boolean;
var
  Scalar: TYAMLScalar;
begin
  AValue := '';
  Scalar := ScalarAt(Self, APath);
  Result := Scalar <> nil;
  if Result then
    AValue := Scalar.Value;
end;

function TYAMLNode.TryGetInteger(const APath: array of const; out AValue: Int64): Boolean;
var
  Scalar: TYAMLScalar;
begin
  AValue := 0;
  Scalar := ScalarAt(Self, APath);
  Result := (Scalar <> nil) and (Scalar.ScalarKind = yskInteger) and
    YAMLTextToInteger(Scalar.Value, AValue);
end;

function TYAMLNode.TryGetFloat(const APath: array of const; out AValue: Double): Boolean;
var
  Scalar: TYAMLScalar;
  Int: Int64;
begin
  AValue := 0;
  Scalar := ScalarAt(Self, APath);
  Result := False;
  if Scalar = nil then
    Exit;
  case Scalar.ScalarKind of
    yskInteger:
      if YAMLTextToInteger(Scalar.Value, Int) then
      begin
        AValue := Int;
        Result := True;
      end
      else
        Result := YAMLTextToFloat(Scalar.Value, AValue);
    yskFloat:
      Result := YAMLTextToFloat(Scalar.Value, AValue);
  end;
end;

function TYAMLNode.TryGetBoolean(const APath: array of const; out AValue: Boolean): Boolean;
var
  Scalar: TYAMLScalar;
begin
  AValue := False;
  Scalar := ScalarAt(Self, APath);
  Result := (Scalar <> nil) and (Scalar.ScalarKind = yskBoolean) and
    YAMLTextToBoolean(Scalar.Value, AValue);
end;

function TYAMLNode.GetAsDateTime: TDateTime;
var
  Node: TYAMLNode;
begin
  Node := Resolved;
  if not (Node is TYAMLScalar) or Node.IsNull then
    raise Node.ConversionError('a timestamp');
  if not YAMLTextToDateTime(TYAMLScalar(Node).Value, Result) then
    raise EYAMLException.CreateFmt('expected a timestamp, found "%s"%s',
      [TYAMLScalar(Node).Value, Node.PositionText]);
end;

function TYAMLNode.GetDateTime(const APath: array of const; ADefault: TDateTime): TDateTime;
var
  Node: TYAMLNode;
begin
  Node := FindPath(APath);
  if (Node = nil) or Node.IsNull then
    Exit(ADefault);
  try
    Result := Node.AsDateTime;
  except
    on E: EYAMLException do
      RaiseWithPath(E, APath);
  end;
end;

function TYAMLNode.TryGetDateTime(const APath: array of const; out AValue: TDateTime): Boolean;
var
  Scalar: TYAMLScalar;
begin
  AValue := 0;
  Scalar := ScalarAt(Self, APath);
  Result := (Scalar <> nil) and YAMLTextToDateTime(Scalar.Value, AValue);
end;

{ TYAMLScalar }

constructor TYAMLScalar.Create(const AValue: string; AScalarKind: TYAMLScalarKind;
  AStyle: TYAMLScalarStyle);
begin
  inherited Create;
  FValue := AValue;
  FScalarKind := AScalarKind;
  FStyle := AStyle;
end;

function TYAMLScalar.GetKind: TYAMLNodeKind;
begin
  Result := ynkScalar;
end;

function TYAMLScalar.KindName: string;
const
  Names: array[TYAMLScalarKind] of string = ('a null', 'a boolean', 'an integer', 'a float', 'a string');
begin
  Result := Names[FScalarKind];
end;

function TYAMLScalar.ResolvedTag: string;
const
  Tags: array[TYAMLScalarKind] of string = (YAMLTagNull, YAMLTagBool, YAMLTagInt, YAMLTagFloat, YAMLTagStr);
begin
  if (FTag <> '') and (FTag <> '!') then
    Result := FTag
  else
    Result := Tags[FScalarKind];
end;

function TYAMLScalar.IsNull: Boolean;
begin
  Result := FScalarKind = yskNull;
end;

function TYAMLScalar.GetAsString: string;
begin
  if FScalarKind = yskNull then
    Result := ''
  else
    Result := FValue;
end;

function TYAMLScalar.GetAsInteger: Int64;
begin
  if FScalarKind <> yskInteger then
    raise ConversionError('an integer');
  if not YAMLTextToInteger(FValue, Result) then
    raise EYAMLException.CreateFmt('integer "%s" is invalid or out of range%s', [FValue, PositionText]);
end;

function TYAMLScalar.GetAsFloat: Double;
var
  Int: Int64;
begin
  case FScalarKind of
    yskInteger:
      if YAMLTextToInteger(FValue, Int) then
        Exit(Int)
      else if YAMLTextToFloat(FValue, Result) then
        Exit;  // a decimal integer beyond Int64
    yskFloat:
      if YAMLTextToFloat(FValue, Result) then
        Exit;
  else
    raise ConversionError('a number');
  end;
  raise EYAMLException.CreateFmt('number "%s" is invalid%s', [FValue, PositionText]);
end;

function TYAMLScalar.GetAsBoolean: Boolean;
begin
  if FScalarKind <> yskBoolean then
    raise ConversionError('a boolean');
  if not YAMLTextToBoolean(FValue, Result) then
    raise EYAMLException.CreateFmt('boolean "%s" is invalid%s', [FValue, PositionText]);
end;

function TYAMLScalar.GetAsScalar: TYAMLScalar;
begin
  Result := Self;
end;

{ TYAMLSequenceEnumerator }

function TYAMLSequenceEnumerator.GetCurrent: TYAMLNode;
begin
  Result := FSequence.FItems[FIndex];
end;

function TYAMLSequenceEnumerator.MoveNext: Boolean;
begin
  Inc(FIndex);
  Result := FIndex < FSequence.FCount;
end;

{ TYAMLSequence }

destructor TYAMLSequence.Destroy;
begin
  Clear;
  inherited Destroy;
end;

function TYAMLSequence.GetKind: TYAMLNodeKind;
begin
  Result := ynkSequence;
end;

function TYAMLSequence.GetAsSequence: TYAMLSequence;
begin
  Result := Self;
end;

function TYAMLSequence.KindName: string;
begin
  Result := 'a sequence';
end;

function TYAMLSequence.ResolvedTag: string;
begin
  if (FTag <> '') and (FTag <> '!') then
    Result := FTag
  else
    Result := YAMLTagSeq;
end;

procedure TYAMLSequence.CheckIndex(AIndex: Integer);
begin
  if (AIndex < 0) or (AIndex >= FCount) then
    raise EYAMLException.CreateFmt('sequence index %d out of range (count %d)', [AIndex, FCount]);
end;

function TYAMLSequence.GetItem(AIndex: Integer): TYAMLNode;
begin
  CheckIndex(AIndex);
  Result := FItems[AIndex];
end;

function TYAMLSequence.Add(ANode: TYAMLNode): Integer;
begin
  Result := FCount;
  Insert(FCount, ANode);
end;

procedure TYAMLSequence.Insert(AIndex: Integer; ANode: TYAMLNode);
begin
  if ANode = nil then
    raise EYAMLException.Create('cannot add nil to a sequence');
  if (AIndex < 0) or (AIndex > FCount) then
  begin
    ANode.Free;
    raise EYAMLException.CreateFmt('sequence index %d out of range (count %d)', [AIndex, FCount]);
  end;
  if FCount = Length(FItems) then
    SetLength(FItems, FCount * 2 + 4);
  if AIndex < FCount then
    Move(FItems[AIndex], FItems[AIndex + 1], (FCount - AIndex) * SizeOf(TYAMLNode));
  FItems[AIndex] := ANode;
  Inc(FCount);
end;

procedure TYAMLSequence.Delete(AIndex: Integer);
var
  Node: TYAMLNode;
begin
  CheckIndex(AIndex);
  Node := FItems[AIndex];
  Dec(FCount);
  if AIndex < FCount then
    Move(FItems[AIndex + 1], FItems[AIndex], (FCount - AIndex) * SizeOf(TYAMLNode));
  FItems[FCount] := nil;
  Node.Free;
end;

procedure TYAMLSequence.Clear;
var
  I: Integer;
begin
  for I := 0 to FCount - 1 do
    FItems[I].Free;
  FItems := nil;
  FCount := 0;
end;

function TYAMLSequence.GetEnumerator: TYAMLSequenceEnumerator;
begin
  Result.FSequence := Self;
  Result.FIndex := -1;
end;

{ TYAMLMappingEnumerator }

function TYAMLMappingEnumerator.GetCurrent: TYAMLPair;
begin
  Result.Key := FMapping.GetKeyText(FIndex);
  Result.KeyNode := FMapping.FKeys[FIndex];
  Result.Value := FMapping.FValues[FIndex];
end;

function TYAMLMappingEnumerator.MoveNext: Boolean;
begin
  Inc(FIndex);
  Result := FIndex < FMapping.FCount;
end;

{ TYAMLMapping }

destructor TYAMLMapping.Destroy;
begin
  Clear;
  inherited Destroy;
end;

function TYAMLMapping.GetKind: TYAMLNodeKind;
begin
  Result := ynkMapping;
end;

function TYAMLMapping.GetAsMapping: TYAMLMapping;
begin
  Result := Self;
end;

function TYAMLMapping.KindName: string;
begin
  Result := 'a mapping';
end;

function TYAMLMapping.ResolvedTag: string;
begin
  if (FTag <> '') and (FTag <> '!') then
    Result := FTag
  else
    Result := YAMLTagMap;
end;

procedure TYAMLMapping.CheckIndex(AIndex: Integer);
begin
  if (AIndex < 0) or (AIndex >= FCount) then
    raise EYAMLException.CreateFmt('mapping index %d out of range (count %d)', [AIndex, FCount]);
end;

function TYAMLMapping.GetKey(AIndex: Integer): TYAMLNode;
begin
  CheckIndex(AIndex);
  Result := FKeys[AIndex];
end;

function TYAMLMapping.GetValue(AIndex: Integer): TYAMLNode;
begin
  CheckIndex(AIndex);
  Result := FValues[AIndex];
end;

function TYAMLMapping.GetKeyText(AIndex: Integer): string;
var
  Key: TYAMLNode;
begin
  CheckIndex(AIndex);
  Key := FKeys[AIndex].Resolved;
  if Key is TYAMLScalar then
    Result := TYAMLScalar(Key).Value
  else
    Result := '';
end;

procedure TYAMLMapping.Append(AKey, AValue: TYAMLNode);
begin
  if (AKey = nil) or (AValue = nil) then
  begin
    AKey.Free;
    AValue.Free;
    raise EYAMLException.Create('cannot add nil to a mapping');
  end;
  if FCount = Length(FKeys) then
  begin
    SetLength(FKeys, FCount * 2 + 4);
    SetLength(FValues, Length(FKeys));
  end;
  FKeys[FCount] := AKey;
  FValues[FCount] := AValue;
  Inc(FCount);
  if IsYAMLMergeKey(AKey) then
    FMergeKeys := True;
end;

procedure TYAMLMapping.Add(const AKey: string; AValue: TYAMLNode);
begin
  if IndexOf(AKey) >= 0 then
  begin
    AValue.Free;
    raise EYAMLException.CreateFmt('duplicate mapping key "%s"', [AKey]);
  end;
  if AValue = nil then
    raise EYAMLException.Create('cannot add nil to a mapping');
  Append(TYAMLScalar.Create(AKey), AValue);
end;

procedure TYAMLMapping.Add(AKey, AValue: TYAMLNode);
var
  Key: TYAMLNode;
  Text: string;
begin
  if (AKey <> nil) and (AValue <> nil) then
  begin
    Key := AKey.Resolved;
    if (Key is TYAMLScalar) and (IndexOf(TYAMLScalar(Key).Value) >= 0) then
    begin
      Text := TYAMLScalar(Key).Value;
      AKey.Free;
      AValue.Free;
      raise EYAMLException.CreateFmt('duplicate mapping key "%s"', [Text]);
    end;
  end;
  Append(AKey, AValue);
end;

function TYAMLMapping.IndexOf(const AKey: string): Integer;
var
  Key: TYAMLNode;
begin
  for Result := 0 to FCount - 1 do
  begin
    Key := FKeys[Result].Resolved;
    if (Key is TYAMLScalar) and (TYAMLScalar(Key).Value = AKey) then
      Exit;
  end;
  Result := -1;
end;

function TYAMLMapping.Find(const AKey: string): TYAMLNode;
var
  Index, VisitedCount: Integer;
  Visited: TMappingArray;
begin
  Index := IndexOf(AKey);
  if Index >= 0 then
    Exit(FValues[Index]);
  Result := nil;
  if FMergeKeys then
  begin
    Visited := nil;
    VisitedCount := 0;
    Result := FindMerged(AKey, Visited, VisitedCount);
  end;
end;

{ Searches the mappings merged into this one, depth first in the order of the
  '<<' entries. Each mapping is searched once, so alias cycles and repeated
  merges cost linear time }
function TYAMLMapping.FindMerged(const AKey: string; var AVisited: TMappingArray;
  var AVisitedCount: Integer): TYAMLNode;

  function Search(ASource: TYAMLNode): TYAMLNode;
  var
    Source: TYAMLMapping;
    I, Index: Integer;
  begin
    Result := nil;
    if not (ASource.Resolved is TYAMLMapping) then
      Exit;
    Source := TYAMLMapping(ASource.Resolved);
    for I := 0 to AVisitedCount - 1 do
      if AVisited[I] = Source then
        Exit;
    if AVisitedCount = Length(AVisited) then
      SetLength(AVisited, AVisitedCount * 2 + 4);
    AVisited[AVisitedCount] := Source;
    Inc(AVisitedCount);

    Index := Source.IndexOf(AKey);
    if Index >= 0 then
      Result := Source.FValues[Index]
    else if Source.FMergeKeys then
      Result := Source.FindMerged(AKey, AVisited, AVisitedCount);
  end;

var
  I, J: Integer;
  Value: TYAMLNode;
begin
  Result := nil;
  if AVisitedCount = 0 then
  begin
    SetLength(AVisited, 4);
    AVisited[0] := Self;
    AVisitedCount := 1;
  end;
  for I := 0 to FCount - 1 do
    if IsYAMLMergeKey(FKeys[I]) then
    begin
      Value := FValues[I].Resolved;
      if Value is TYAMLSequence then
      begin
        { '<<: [*a, *b]': earlier mappings win }
        for J := 0 to TYAMLSequence(Value).Count - 1 do
        begin
          Result := Search(TYAMLSequence(Value).Items[J]);
          if Result <> nil then
            Exit;
        end;
      end
      else
      begin
        Result := Search(Value);
        if Result <> nil then
          Exit;
      end;
    end;
end;

function TYAMLMapping.Contains(const AKey: string): Boolean;
begin
  Result := Find(AKey) <> nil;
end;

procedure TYAMLMapping.Delete(AIndex: Integer);
var
  Key, Value: TYAMLNode;
begin
  CheckIndex(AIndex);
  Key := FKeys[AIndex];
  Value := FValues[AIndex];
  Dec(FCount);
  if AIndex < FCount then
  begin
    Move(FKeys[AIndex + 1], FKeys[AIndex], (FCount - AIndex) * SizeOf(TYAMLNode));
    Move(FValues[AIndex + 1], FValues[AIndex], (FCount - AIndex) * SizeOf(TYAMLNode));
  end;
  FKeys[FCount] := nil;
  FValues[FCount] := nil;
  Key.Free;
  Value.Free;
end;

function TYAMLMapping.Remove(const AKey: string): Boolean;
var
  Index: Integer;
begin
  Index := IndexOf(AKey);
  Result := Index >= 0;
  if Result then
    Delete(Index);
end;

procedure TYAMLMapping.Clear;
var
  I: Integer;
begin
  for I := 0 to FCount - 1 do
  begin
    FKeys[I].Free;
    FValues[I].Free;
  end;
  FKeys := nil;
  FValues := nil;
  FCount := 0;
end;

function TYAMLMapping.GetEnumerator: TYAMLMappingEnumerator;
begin
  Result.FMapping := Self;
  Result.FIndex := -1;
end;

{ TYAMLAlias }

constructor TYAMLAlias.Create(const AName: string; ATarget: TYAMLNode);
begin
  inherited Create;
  if ATarget = nil then
    raise EYAMLException.Create('an alias needs a target');
  FName := AName;
  FTarget := ATarget.Resolved;
end;

function TYAMLAlias.GetKind: TYAMLNodeKind;
begin
  Result := ynkAlias;
end;

function TYAMLAlias.Resolved: TYAMLNode;
begin
  Result := FTarget;
end;

function TYAMLAlias.ResolvedTag: string;
begin
  Result := FTarget.ResolvedTag;
end;

function TYAMLAlias.IsNull: Boolean;
begin
  Result := FTarget.IsNull;
end;

function TYAMLAlias.KindName: string;
begin
  Result := FTarget.KindName;
end;

function TYAMLAlias.GetAsString: string;
begin
  Result := FTarget.AsString;
end;

function TYAMLAlias.GetAsInteger: Int64;
begin
  Result := FTarget.AsInteger;
end;

function TYAMLAlias.GetAsFloat: Double;
begin
  Result := FTarget.AsFloat;
end;

function TYAMLAlias.GetAsBoolean: Boolean;
begin
  Result := FTarget.AsBoolean;
end;

function TYAMLAlias.GetAsScalar: TYAMLScalar;
begin
  Result := FTarget.AsScalar;
end;

function TYAMLAlias.GetAsSequence: TYAMLSequence;
begin
  Result := FTarget.AsSequence;
end;

function TYAMLAlias.GetAsMapping: TYAMLMapping;
begin
  Result := FTarget.AsMapping;
end;

{ TYAMLDocument }

constructor TYAMLDocument.Create(ARoot: TYAMLNode);
begin
  inherited Create;
  FRoot := ARoot;
end;

destructor TYAMLDocument.Destroy;
begin
  FRoot.Free;
  inherited Destroy;
end;

procedure TYAMLDocument.SetRoot(AValue: TYAMLNode);
begin
  if AValue = FRoot then
    Exit;
  FRoot.Free;
  FRoot := AValue;
end;

function TYAMLDocument.FindPath(const APath: array of const): TYAMLNode;
begin
  if FRoot = nil then
    Result := nil
  else
    Result := FRoot.FindPath(APath);
end;

function TYAMLDocument.GetString(const APath: array of const; const ADefault: string): string;
begin
  if FRoot = nil then
    Result := ADefault
  else
    Result := FRoot.GetString(APath, ADefault);
end;

function TYAMLDocument.GetInteger(const APath: array of const; ADefault: Int64): Int64;
begin
  if FRoot = nil then
    Result := ADefault
  else
    Result := FRoot.GetInteger(APath, ADefault);
end;

function TYAMLDocument.GetFloat(const APath: array of const; ADefault: Double): Double;
begin
  if FRoot = nil then
    Result := ADefault
  else
    Result := FRoot.GetFloat(APath, ADefault);
end;

function TYAMLDocument.GetBoolean(const APath: array of const; ADefault: Boolean): Boolean;
begin
  if FRoot = nil then
    Result := ADefault
  else
    Result := FRoot.GetBoolean(APath, ADefault);
end;

function TYAMLDocument.GetSequence(const APath: array of const): TYAMLSequence;
begin
  if FRoot = nil then
    Result := nil
  else
    Result := FRoot.GetSequence(APath);
end;

function TYAMLDocument.GetMapping(const APath: array of const): TYAMLMapping;
begin
  if FRoot = nil then
    Result := nil
  else
    Result := FRoot.GetMapping(APath);
end;

function TYAMLDocument.TryGetString(const APath: array of const; out AValue: string): Boolean;
begin
  AValue := '';
  Result := (FRoot <> nil) and FRoot.TryGetString(APath, AValue);
end;

function TYAMLDocument.TryGetInteger(const APath: array of const; out AValue: Int64): Boolean;
begin
  AValue := 0;
  Result := (FRoot <> nil) and FRoot.TryGetInteger(APath, AValue);
end;

function TYAMLDocument.TryGetFloat(const APath: array of const; out AValue: Double): Boolean;
begin
  AValue := 0;
  Result := (FRoot <> nil) and FRoot.TryGetFloat(APath, AValue);
end;

function TYAMLDocument.TryGetBoolean(const APath: array of const; out AValue: Boolean): Boolean;
begin
  AValue := False;
  Result := (FRoot <> nil) and FRoot.TryGetBoolean(APath, AValue);
end;

function TYAMLDocument.GetDateTime(const APath: array of const; ADefault: TDateTime): TDateTime;
begin
  if FRoot = nil then
    Result := ADefault
  else
    Result := FRoot.GetDateTime(APath, ADefault);
end;

function TYAMLDocument.TryGetDateTime(const APath: array of const; out AValue: TDateTime): Boolean;
begin
  AValue := 0;
  Result := (FRoot <> nil) and FRoot.TryGetDateTime(APath, AValue);
end;

{ TYAMLStreamEnumerator }

function TYAMLStreamEnumerator.GetCurrent: TYAMLDocument;
begin
  Result := FStream.FDocuments[FIndex];
end;

function TYAMLStreamEnumerator.MoveNext: Boolean;
begin
  Inc(FIndex);
  Result := FIndex < FStream.FCount;
end;

{ TYAMLStream }

destructor TYAMLStream.Destroy;
var
  I: Integer;
begin
  for I := 0 to FCount - 1 do
    FDocuments[I].Free;
  inherited Destroy;
end;

function TYAMLStream.GetDocument(AIndex: Integer): TYAMLDocument;
begin
  if (AIndex < 0) or (AIndex >= FCount) then
    raise EYAMLException.CreateFmt('document index %d out of range (count %d)', [AIndex, FCount]);
  Result := FDocuments[AIndex];
end;

function TYAMLStream.Add(ADocument: TYAMLDocument): Integer;
begin
  if FCount = Length(FDocuments) then
    SetLength(FDocuments, FCount * 2 + 4);
  FDocuments[FCount] := ADocument;
  Result := FCount;
  Inc(FCount);
end;

function TYAMLStream.Extract(AIndex: Integer): TYAMLDocument;
begin
  Result := GetDocument(AIndex);
  Dec(FCount);
  if AIndex < FCount then
    Move(FDocuments[AIndex + 1], FDocuments[AIndex], (FCount - AIndex) * SizeOf(TYAMLDocument));
  FDocuments[FCount] := nil;
end;

function TYAMLStream.GetEnumerator: TYAMLStreamEnumerator;
begin
  Result.FStream := Self;
  Result.FIndex := -1;
end;

{ Builders }

function YAMLString(const AValue: string): TYAMLScalar;
begin
  Result := TYAMLScalar.Create(AValue, yskString);
end;

function YAMLInteger(AValue: Int64): TYAMLScalar;
begin
  Result := TYAMLScalar.Create(IntToStr(AValue), yskInteger);
end;

function YAMLFloat(AValue: Double): TYAMLScalar;
begin
  Result := TYAMLScalar.Create(YAMLFloatToText(AValue), yskFloat);
end;

function YAMLBoolean(AValue: Boolean): TYAMLScalar;
begin
  if AValue then
    Result := TYAMLScalar.Create('true', yskBoolean)
  else
    Result := TYAMLScalar.Create('false', yskBoolean);
end;

function YAMLNull: TYAMLScalar;
begin
  Result := TYAMLScalar.Create('null', yskNull);
end;

function YAMLDateTime(AValue: TDateTime): TYAMLScalar;
begin
  Result := TYAMLScalar.Create(YAMLDateTimeToText(AValue), yskString);
end;

{ Turns one array-of-const argument into a node }
function NodeFromValue(const AValue: TVarRec; AIndex: Integer): TYAMLNode;
begin
  case AValue.VType of
    vtInteger: Result := YAMLInteger(AValue.VInteger);
    vtInt64: Result := YAMLInteger(AValue.VInt64^);
    vtQWord: Result := TYAMLScalar.Create(IntToStr(AValue.VQWord^), yskInteger);
    vtBoolean: Result := YAMLBoolean(AValue.VBoolean);
    vtExtended: Result := YAMLFloat(AValue.VExtended^);
    vtCurrency: Result := YAMLFloat(AValue.VCurrency^);
    vtChar: Result := YAMLString(AValue.VChar);
    vtWideChar: Result := YAMLString(UTF8Encode(UnicodeString(AValue.VWideChar)));
    vtString: Result := YAMLString(AValue.VString^);
    vtAnsiString: Result := YAMLString(AnsiString(AValue.VAnsiString));
    vtUnicodeString: Result := YAMLString(UTF8Encode(UnicodeString(AValue.VUnicodeString)));
    vtWideString: Result := YAMLString(UTF8Encode(WideString(AValue.VWideString)));
    vtPChar: Result := YAMLString(AnsiString(AValue.VPChar));
    vtPWideChar: Result := YAMLString(UTF8Encode(UnicodeString(AValue.VPWideChar)));
    vtObject:
      if AValue.VObject = nil then
        Result := YAMLNull
      else if AValue.VObject is TYAMLNode then
        Result := TYAMLNode(AValue.VObject)
      else
        raise EYAMLException.CreateFmt('argument %d: a %s is not a YAML node',
          [AIndex, AValue.VObject.ClassName]);
    vtPointer:
      if AValue.VPointer = nil then
        Result := YAMLNull
      else
        raise EYAMLException.CreateFmt('argument %d: a pointer cannot become a YAML value', [AIndex]);
  else
    raise EYAMLException.CreateFmt('argument %d: this type cannot become a YAML value', [AIndex]);
  end;
end;

{ Frees the nodes among AValues[AFrom..]; used when a builder fails part-way }
procedure FreeNodeArguments(const AValues: array of const; AFrom: Integer);
var
  I: Integer;
begin
  for I := AFrom to High(AValues) do
    if (AValues[I].VType = vtObject) and (AValues[I].VObject is TYAMLNode) then
      AValues[I].VObject.Free;
end;

function YAMLSequence(const AItems: array of const): TYAMLSequence;
var
  I, Next: Integer;
begin
  Result := TYAMLSequence.Create;
  Next := 0;
  try
    for I := 0 to High(AItems) do
    begin
      Next := I + 1;
      Result.Add(NodeFromValue(AItems[I], I));
    end;
  except
    Result.Free;
    FreeNodeArguments(AItems, Next);
    raise;
  end;
end;

function YAMLMapping(const APairs: array of const): TYAMLMapping;
var
  I, Next: Integer;
  Key, Value: TYAMLNode;
begin
  Result := TYAMLMapping.Create;
  Next := 0;
  try
    if Odd(Length(APairs)) then
      raise EYAMLException.CreateFmt('YAMLMapping needs a value for every key; found %d arguments',
        [Length(APairs)]);
    I := 0;
    while I < High(APairs) do
    begin
      Next := I + 1;
      Key := NodeFromValue(APairs[I], I);
      Next := I + 2;
      try
        Value := NodeFromValue(APairs[I + 1], I + 1);
      except
        Key.Free;
        raise;
      end;
      Result.Add(Key, Value);  // frees both when the key repeats
      Inc(I, 2);
    end;
  except
    Result.Free;
    FreeNodeArguments(APairs, Next);
    raise;
  end;
end;

end.
