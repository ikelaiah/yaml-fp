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
    'mapping values are not allowed here at line 3, column 7'. }
  EYAMLParserException = class(EYAMLException)
  private
    FReason: string;
    FMark: TYAMLMark;
  public
    { @param AReason What is wrong, without the position
      @param AMark Where the problem was found }
    constructor Create(const AReason: string; const AMark: TYAMLMark);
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

    { Node type; ynkAlias for aliases }
    property Kind: TYAMLNodeKind read GetKind;
    { Explicit tag in full form ('tag:yaml.org,2002:str', '!local', '!' for the
      non-specific tag), or '' when the node has no tag }
    property Tag: string read FTag write FTag;
    { Anchor name without '&', or '' }
    property Anchor: string read FAnchor write FAnchor;
    { Where the node starts in the input; Line 0 for nodes built in code }
    property Mark: TYAMLMark read FMark write FMark;
    property Line: Integer read FMark.Line;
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
    property ScalarKind: TYAMLScalarKind read FScalarKind write FScalarKind;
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
    function GetEnumerator: TYAMLSequenceEnumerator;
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
    function GetKey(AIndex: Integer): TYAMLNode;
    function GetValue(AIndex: Integer): TYAMLNode;
    function GetKeyText(AIndex: Integer): string;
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
    { @returns The value for this key (possibly an alias), or nil }
    function Find(const AKey: string): TYAMLNode;
    function Contains(const AKey: string): Boolean;
    { Removes and frees the pair at AIndex
      @raises EYAMLException if AIndex is out of range }
    procedure Delete(AIndex: Integer);
    { Removes and frees the pair with this key
      @returns False if the key was not present }
    function Remove(const AKey: string): Boolean;
    { Removes and frees every pair }
    procedure Clear;
    function GetEnumerator: TYAMLMappingEnumerator;
    property Count: Integer read FCount;
    property Keys[AIndex: Integer]: TYAMLNode read GetKey;
    property Values[AIndex: Integer]: TYAMLNode read GetValue;
    { Text of the key at AIndex, or '' when the key is a collection }
    property KeyText[AIndex: Integer]: string read GetKeyText;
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
    { The root node; assigning frees the previous root }
    property Root: TYAMLNode read FRoot write SetRoot;
    { %YAML version; 0.0 when the document had no %YAML directive }
    property VersionMajor: Integer read FVersionMajor write FVersionMajor;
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
    function GetEnumerator: TYAMLStreamEnumerator;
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

constructor EYAMLParserException.Create(const AReason: string; const AMark: TYAMLMark);
begin
  inherited CreateFmt('%s at line %d, column %d', [AReason, AMark.Line, AMark.Column]);
  FReason := AReason;
  FMark := AMark;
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
  Index: Integer;
begin
  Index := IndexOf(AKey);
  if Index >= 0 then
    Result := FValues[Index]
  else
    Result := nil;
end;

function TYAMLMapping.Contains(const AKey: string): Boolean;
begin
  Result := IndexOf(AKey) >= 0;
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

end.
