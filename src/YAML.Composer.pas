{ YAML.Composer.pas
  Builds node trees from parser events: one TYAMLDocument per YAML document.

  - Scalars get their kind from YAML.Resolver and the chosen schema.
  - Aliases become TYAMLAlias nodes that point at the anchored node; nothing
    is copied, so alias-heavy input ("billion laughs") stays small.
  - Duplicate scalar keys (same text and tag) are rejected unless
    AllowDuplicateKeys is set. Empty keys (': a') may repeat.
  - Nesting deeper than MaxDepth is rejected.
  On any error the partial tree is freed and the exception propagates.
}
unit YAML.Composer;

{$mode objfpc}{$H+}{$J-}

interface

uses
  SysUtils, Classes, YAML.Types, YAML.Parser;

{ Builds the next document from a parser
  @param AParser The event source, at the stream start or between documents
  @param AOptions Schema and limits
  @returns The document, or nil at the end of the stream
  @raises EYAMLParserException on invalid YAML or when a limit is exceeded }
function ComposeYAMLDocument(AParser: TYAMLParser; const AOptions: TYAMLParseOptions): TYAMLDocument;

{ Builds the single document of an input. An empty input gives a document whose root is null
  @param AInput The raw input; UTF-8, UTF-16 or UTF-32
  @param AOptions Schema and limits
  @returns The document; the caller frees it
  @raises EYAMLParserException on invalid YAML, or if the input holds more than one document }
function ComposeYAML(const AInput: RawByteString; const AOptions: TYAMLParseOptions): TYAMLDocument;

{ Builds every document of an input
  @param AInput The raw input; UTF-8, UTF-16 or UTF-32
  @param AOptions Schema and limits
  @returns The documents (none for an empty input); the caller frees the stream
  @raises EYAMLParserException on invalid YAML }
function ComposeYAMLAll(const AInput: RawByteString; const AOptions: TYAMLParseOptions): TYAMLStream;

{ Checks an input size against AOptions.MaxInputBytes
  @param ASize The size in bytes
  @raises EYAMLParserException if the input is too large }
procedure CheckYAMLInputSize(ASize: Int64; const AOptions: TYAMLParseOptions);

implementation

uses
  YAML.Resolver;

type
  { A set of strings (open addressing, FNV-1a hash) }
  TKeySet = class
  private
    FSlots: array of string;
    FUsed: array of Boolean;
    FCount: Integer;
    function Slot(const AKey: string): Integer;
    procedure Grow;
  public
    constructor Create;
    { @returns False if AKey was already present }
    function Add(const AKey: string): Boolean;
  end;

  { An open collection }
  TFrame = record
    Node: TYAMLNode;
    { Mappings: the key waiting for its value, or nil }
    PendingKey: TYAMLNode;
    { Mappings with many keys: tag + #0 + text of each scalar key }
    Keys: TKeySet;
  end;

  TComposer = class
  private
    FParser: TYAMLParser;
    FOptions: TYAMLParseOptions;
    FDocument: TYAMLDocument;
    FAnchors: TStringList;
    FFrames: array of TFrame;
    FDepth: Integer;
    FPending: TYAMLNode;
    procedure Attach(ANode: TYAMLNode);
    procedure CheckDuplicateKey(var AFrame: TFrame; AKey: TYAMLNode);
    procedure Push(ANode: TYAMLNode; const AMark: TYAMLMark);
    procedure Pop;
    procedure RegisterAnchor(ANode: TYAMLNode; const AAnchor: string);
    function NewScalar(const AEvent: TYAMLEvent): TYAMLNode;
    function NewAlias(const AEvent: TYAMLEvent): TYAMLNode;
    procedure Cleanup;
  public
    constructor Create(AParser: TYAMLParser; const AOptions: TYAMLParseOptions);
    destructor Destroy; override;
    function Compose(const AStart: TYAMLEvent): TYAMLDocument;
  end;

const
  { Mappings with more keys than this use a hash set for duplicate checks }
  LinearKeyCheckLimit = 16;

{ An error at AMark with the source line and a caret }
function ParserError(AParser: TYAMLParser; const AReason: string;
  const AMark: TYAMLMark): EYAMLParserException;
begin
  Result := EYAMLParserException.Create(AReason, AMark, AParser.Snippet(AMark));
end;

{ TKeySet }

constructor TKeySet.Create;
begin
  inherited Create;
  SetLength(FSlots, 64);
  SetLength(FUsed, 64);
end;

{$push}{$R-}{$Q-}  // FNV-1a relies on wrap-around multiplication
function TKeySet.Slot(const AKey: string): Integer;
var
  Hash: Cardinal;
  I, Mask: Integer;
begin
  Hash := 2166136261;
  for I := 1 to Length(AKey) do
    Hash := (Hash xor Ord(AKey[I])) * 16777619;
  Mask := Length(FSlots) - 1;
  Result := Integer(Hash and Cardinal(Mask));
  while FUsed[Result] and (FSlots[Result] <> AKey) do
    Result := (Result + 1) and Mask;
end;
{$pop}

procedure TKeySet.Grow;
var
  OldSlots: array of string;
  OldUsed: array of Boolean;
  I, Index: Integer;
begin
  OldSlots := FSlots;
  OldUsed := FUsed;
  FSlots := nil;
  FUsed := nil;
  SetLength(FSlots, Length(OldSlots) * 2);
  SetLength(FUsed, Length(OldSlots) * 2);
  for I := 0 to High(OldSlots) do
    if OldUsed[I] then
    begin
      Index := Slot(OldSlots[I]);
      FSlots[Index] := OldSlots[I];
      FUsed[Index] := True;
    end;
end;

function TKeySet.Add(const AKey: string): Boolean;
var
  Index: Integer;
begin
  Index := Slot(AKey);
  if FUsed[Index] then
    Exit(False);
  FSlots[Index] := AKey;
  FUsed[Index] := True;
  Inc(FCount);
  if FCount * 2 > Length(FSlots) then
    Grow;
  Result := True;
end;

{ TComposer }

constructor TComposer.Create(AParser: TYAMLParser; const AOptions: TYAMLParseOptions);
begin
  inherited Create;
  FParser := AParser;
  FOptions := AOptions;
  FAnchors := TStringList.Create;
  FAnchors.Sorted := True;
  FAnchors.CaseSensitive := True;
  FAnchors.Duplicates := dupError;
end;

destructor TComposer.Destroy;
begin
  Cleanup;
  FAnchors.Free;
  inherited Destroy;
end;

procedure TComposer.Cleanup;
var
  I: Integer;
begin
  for I := 0 to FDepth - 1 do
  begin
    FFrames[I].PendingKey.Free;
    FFrames[I].PendingKey := nil;
    FreeAndNil(FFrames[I].Keys);
  end;
  FDepth := 0;
  FreeAndNil(FPending);
end;

procedure TComposer.RegisterAnchor(ANode: TYAMLNode; const AAnchor: string);
var
  Index: Integer;
begin
  if AAnchor = '' then
    Exit;
  ANode.Anchor := AAnchor;
  { A repeated anchor name refers to the latest node from here on }
  if FAnchors.Find(AAnchor, Index) then
    FAnchors.Objects[Index] := ANode
  else
    FAnchors.AddObject(AAnchor, ANode);
end;

function TComposer.NewScalar(const AEvent: TYAMLEvent): TYAMLNode;
var
  Kind: TYAMLScalarKind;
begin
  if not ResolveYAMLScalar(AEvent.Value, AEvent.Style, AEvent.Tag, FOptions.Schema, Kind) then
    raise ParserError(FParser,
      Format('plain scalar "%s" is not valid in the JSON schema', [AEvent.Value]), AEvent.StartMark);
  Result := TYAMLScalar.Create(AEvent.Value, Kind, AEvent.Style);
  Result.Tag := AEvent.Tag;
  Result.Mark := AEvent.StartMark;
end;

function TComposer.NewAlias(const AEvent: TYAMLEvent): TYAMLNode;
var
  Index: Integer;
begin
  if not FAnchors.Find(AEvent.Anchor, Index) then
    raise ParserError(FParser, Format('found undefined alias "%s"', [AEvent.Anchor]),
      AEvent.StartMark);
  Result := TYAMLAlias.Create(AEvent.Anchor, TYAMLNode(FAnchors.Objects[Index]));
  Result.Mark := AEvent.StartMark;
end;

procedure TComposer.CheckDuplicateKey(var AFrame: TFrame; AKey: TYAMLNode);
var
  Map: TYAMLMapping;
  Key, Other: TYAMLNode;
  Id: string;
  I: Integer;
begin
  Key := AKey.Resolved;
  if not (Key is TYAMLScalar) then
    Exit;
  { Empty keys (': a') may repeat: the yaml-test-suite treats them as valid }
  if (TYAMLScalar(Key).Value = '') and Key.IsNull then
    Exit;
  Map := TYAMLMapping(AFrame.Node);
  Id := Key.ResolvedTag + #0 + TYAMLScalar(Key).Value;
  if AFrame.Keys = nil then
  begin
    for I := 0 to Map.Count - 1 do
    begin
      Other := Map.Keys[I].Resolved;
      if (Other is TYAMLScalar) and (TYAMLScalar(Other).Value = TYAMLScalar(Key).Value)
        and (Other.ResolvedTag = Key.ResolvedTag) then
        raise ParserError(FParser,
          Format('found duplicate mapping key "%s"', [TYAMLScalar(Key).Value]), AKey.Mark);
    end;
    if Map.Count < LinearKeyCheckLimit then
      Exit;
    { Switch to a hash set holding every key so far }
    AFrame.Keys := TKeySet.Create;
    for I := 0 to Map.Count - 1 do
    begin
      Other := Map.Keys[I].Resolved;
      if Other is TYAMLScalar then
        AFrame.Keys.Add(Other.ResolvedTag + #0 + TYAMLScalar(Other).Value);
    end;
  end;
  if not AFrame.Keys.Add(Id) then
    raise ParserError(FParser,
      Format('found duplicate mapping key "%s"', [TYAMLScalar(Key).Value]), AKey.Mark);
end;

{ Places a new node: as the root, a sequence item, a mapping key or a mapping value.
  On success the node is owned by the tree (or held as a pending key) }
procedure TComposer.Attach(ANode: TYAMLNode);
var
  Key: TYAMLNode;
begin
  FPending := ANode;
  if FDepth = 0 then
    FDocument.Root := ANode
  else
    with FFrames[FDepth - 1] do
      if Node is TYAMLSequence then
        TYAMLSequence(Node).Add(ANode)
      else if PendingKey = nil then
        PendingKey := ANode
      else
      begin
        Key := PendingKey;
        if not FOptions.AllowDuplicateKeys then
          CheckDuplicateKey(FFrames[FDepth - 1], Key);
        PendingKey := nil;
        TYAMLMapping(Node).Append(Key, ANode);
        if not FOptions.MergeKeys then
          TYAMLMapping(Node).MergeKeys := False;
      end;
  FPending := nil;
end;

procedure TComposer.Push(ANode: TYAMLNode; const AMark: TYAMLMark);
begin
  if (FOptions.MaxDepth > 0) and (FDepth >= FOptions.MaxDepth) then
    raise ParserError(FParser,
      Format('collections are nested deeper than the limit of %d', [FOptions.MaxDepth]), AMark);
  if FDepth = Length(FFrames) then
    SetLength(FFrames, FDepth * 2 + 8);
  FFrames[FDepth] := Default(TFrame);
  FFrames[FDepth].Node := ANode;
  Inc(FDepth);
end;

procedure TComposer.Pop;
begin
  Dec(FDepth);
  FreeAndNil(FFrames[FDepth].Keys);
end;

function TComposer.Compose(const AStart: TYAMLEvent): TYAMLDocument;
var
  Event: TYAMLEvent;
  Node: TYAMLNode;
begin
  FDocument := TYAMLDocument.Create;
  try
    FDocument.VersionMajor := AStart.VersionMajor;
    FDocument.VersionMinor := AStart.VersionMinor;
    FDocument.TagDirectives := AStart.TagDirectives;
    FDocument.ExplicitStart := not AStart.Implicit;
    repeat
      Event := FParser.Next;
      case Event.Kind of
        yevScalar:
          begin
            Node := NewScalar(Event);
            FPending := Node;
            RegisterAnchor(Node, Event.Anchor);
            Attach(Node);
          end;
        yevAlias:
          Attach(NewAlias(Event));
        yevSequenceStart, yevMappingStart:
          begin
            if Event.Kind = yevSequenceStart then
            begin
              Node := TYAMLSequence.Create;
              TYAMLSequence(Node).Flow := Event.Flow;
            end
            else
            begin
              Node := TYAMLMapping.Create;
              TYAMLMapping(Node).Flow := Event.Flow;
            end;
            FPending := Node;
            Node.Tag := Event.Tag;
            Node.Mark := Event.StartMark;
            RegisterAnchor(Node, Event.Anchor);
            Attach(Node);
            Push(Node, Event.StartMark);
          end;
        yevSequenceEnd, yevMappingEnd:
          Pop;
        yevDocumentEnd:
          FDocument.ExplicitEnd := not Event.Implicit;
      else
        raise ParserError(FParser, 'unexpected event in document', Event.StartMark);
      end;
    until Event.Kind = yevDocumentEnd;
    Result := FDocument;
    FDocument := nil;
  except
    Cleanup;
    FreeAndNil(FDocument);
    raise;
  end;
end;

{ Routines }

function ComposeYAMLDocument(AParser: TYAMLParser; const AOptions: TYAMLParseOptions): TYAMLDocument;
var
  Event: TYAMLEvent;
  Composer: TComposer;
begin
  Event := AParser.Next;
  if Event.Kind = yevStreamStart then
    Event := AParser.Next;
  if Event.Kind = yevStreamEnd then
    Exit(nil);
  if Event.Kind <> yevDocumentStart then
    raise ParserError(AParser, 'expected the start of a document', Event.StartMark);
  Composer := TComposer.Create(AParser, AOptions);
  try
    Result := Composer.Compose(Event);
  finally
    Composer.Free;
  end;
end;

function ComposeYAML(const AInput: RawByteString; const AOptions: TYAMLParseOptions): TYAMLDocument;
var
  Parser: TYAMLParser;
  Event: TYAMLEvent;
begin
  CheckYAMLInputSize(Length(AInput), AOptions);
  Parser := TYAMLParser.Create(AInput);
  try
    Result := ComposeYAMLDocument(Parser, AOptions);
    if Result = nil then
      Exit(TYAMLDocument.Create(TYAMLScalar.Create('', yskNull)));
    try
      Event := Parser.Next;
      if Event.Kind = yevDocumentStart then
        raise ParserError(Parser,
          'expected a single document but found another; use ParseYAMLAll for multi-document input',
          Event.StartMark);
    except
      FreeAndNil(Result);
      raise;
    end;
  finally
    Parser.Free;
  end;
end;

procedure CheckYAMLInputSize(ASize: Int64; const AOptions: TYAMLParseOptions);
begin
  if (AOptions.MaxInputBytes > 0) and (ASize > AOptions.MaxInputBytes) then
    raise EYAMLParserException.Create(Format('input is %d bytes, more than the limit of %d',
      [ASize, AOptions.MaxInputBytes]), YAMLMark(1, 1, 0));
end;

function ComposeYAMLAll(const AInput: RawByteString; const AOptions: TYAMLParseOptions): TYAMLStream;
var
  Parser: TYAMLParser;
  Document: TYAMLDocument;
begin
  CheckYAMLInputSize(Length(AInput), AOptions);
  Result := TYAMLStream.Create;
  try
    Parser := TYAMLParser.Create(AInput);
    try
      repeat
        Document := ComposeYAMLDocument(Parser, AOptions);
        if Document <> nil then
          Result.Add(Document);
      until Document = nil;
    finally
      Parser.Free;
    end;
  except
    Result.Free;
    raise;
  end;
end;

end.
