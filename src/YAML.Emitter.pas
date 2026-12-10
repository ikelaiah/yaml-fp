unit YAML.Emitter;

{ Events → YAML text.

  TYAMLEmitter takes events (from TYAMLParser, YAML.Serializer or your own code)
  and writes YAML. It collects the events of one document, then writes the
  document with a recursive walk:

    WriteDocument
      └─ WriteNode ─┬─ alias                       *name
                    ├─ WriteScalar                 plain  'single'  "double"  |  >
                    └─ WriteCollection ─┬─ WriteBlockSequence    - item
                                        ├─ WriteBlockMapping     key: value   or   ? key / : value
                                        ├─ WriteFlowSequence     [a, b]
                                        └─ WriteFlowMapping      (braces) a: 1

  Every scalar goes through ChooseStyle. With PreserveStyle, the requested
  style is kept; otherwise, and always for yssAny, the tidiest style with the
  same meaning is picked. If that style cannot hold the text where the scalar
  stands, the nearest one that can is used: block → double-quoted; plain →
  literal (multi-line text) or single-quoted → double-quoted. AnalyzeScalar
  finds which styles can hold the text. Diagram: docs/Architecture.md. }

{$mode objfpc}{$H+}{$J-}

interface

uses
  Classes, YAML.Types, YAML.Parser;

type
  { Writes events as YAML text }
  TYAMLEmitter = class
  private
    type
      { Where a node stands; decides the allowed styles and layouts }
      TPlace = (
        plRoot,           // the document's root node
        plSequenceItem,   // after '- '
        plExplicitEntry,  // after '? ' or ': ' of a complex mapping entry
        plMappingKey,     // a simple key, before ':'
        plMappingValue,   // after 'key:'
        plFlowItem,       // inside [ ]
        plFlowKey,        // a key inside { }
        plFlowValue       // a value inside { }
      );

      { Which styles can hold a scalar's text }
      TScalarFacts = record
        Multiline: Boolean;     // holds a line break
        BlockPlain: Boolean;    // plain is allowed outside [ ] and { }
        FlowPlain: Boolean;     // plain is allowed inside them
        BlockKeyPlain: Boolean; // plain is allowed as a key outside [ ] and { }:
                                // a final ':' is fine, as ': ' follows ('a::: b')
        FlowKeyPlain: Boolean;  // ... and inside them
        SingleQuoted: Boolean;  // 'single' can hold it
        Block: Boolean;         // | and > can hold it
        TidyBlock: Boolean;     // ... with no white space at line ends
        HasTab: Boolean;        // holds a tab, invisible unless escaped
        MarkerLike: Boolean;    // starts with '---' or '...': at column 0 it would end the document
      end;

      { A collection still open while a document is collected }
      TOpenNode = record
        Start: Integer;
        Children: Integer;
      end;

      { Output position, to undo a trial write }
      TOutputMark = record
        Length: SizeInt;
        Column: Integer;
        LineStart, Whitespace, AfterName: Boolean;
      end;

      TState = (esStreamStart, esStream, esDocument, esDone, esFailed);
  private
    FOptions: TYAMLEmitOptions;
    FIndent: Integer;
    FState: TState;

    { The document being collected }
    FEvents: array of TYAMLEvent;
    FEnds: array of Integer;  // FEnds[I]: index of the event that ends the node starting at I
    FEventCount: Integer;
    FOpen: array of TOpenNode;
    FOpenCount: Integer;
    FHasRoot: Boolean;
    FDocumentCount: Integer;
    FLastEndImplicit: Boolean;
    FHandles: TYAMLTagDirectives;

    { Output }
    FDestination: TStream;
    FOut: TYAMLTextBuffer;
    FColumn: Integer;       // characters on the current line
    FLineStart: Boolean;    // the current line holds only indentation
    FWhitespace: Boolean;   // the last character needs no separating space after it
    FAfterName: Boolean;    // an anchor, alias or tag was written last
    FSingleLine: Integer;   // > 0 while writing a simple key

    { Collecting events }
    procedure Fail(const AEvent: TYAMLEvent; const AExpected: string);
    procedure StartDocument(const AEvent: TYAMLEvent);
    procedure AddDocumentEvent(const AEvent: TYAMLEvent);
    procedure FlushDocument;
    function Append(const AEvent: TYAMLEvent): Integer;

    { Output primitives }
    procedure Put(const AText: string);
    procedure PutChar(AChar: Char);
    procedure PutBytes(const AText: string; AStart, ACount: SizeInt);
    procedure PutBreak;
    procedure PadTo(AColumn: Integer);
    procedure NewLine(AIndent: Integer);
    procedure Separate;
    procedure PutLine(const AText: string);
    function SaveOutput: TOutputMark;
    procedure RestoreOutput(const AMark: TOutputMark);

    { Documents and nodes }
    procedure WriteDocument;
    procedure WriteNode(var AIndex: Integer; APlace: TPlace; AParent: Integer);
    function WriteProperties(const AEvent: TYAMLEvent): Boolean;
    procedure WriteCollection(var AIndex: Integer; APlace: TPlace; AParent: Integer);
    procedure WriteBlockSequence(var AIndex: Integer; AColumn: Integer; AInline: Boolean);
    procedure WriteBlockMapping(var AIndex: Integer; AColumn: Integer; AInline: Boolean);
    procedure WriteFlowSequence(var AIndex: Integer; AParent: Integer);
    procedure WriteFlowMapping(var AIndex: Integer; AParent: Integer);
    function TryWriteSimpleKey(var AIndex: Integer; APlace: TPlace; AParent: Integer): Boolean;
    procedure FlowSeparator(AIndent, ANextWidth: Integer);
    function WritesAsFlow(AIndex: Integer; APlace: TPlace): Boolean;
    function NodeWidth(AIndex: Integer): Integer;

    { Scalars }
    function AnalyzeScalar(const AValue: string): TScalarFacts;
    function ChooseStyle(const AEvent: TYAMLEvent; APlace: TPlace;
      const AFacts: TScalarFacts): TYAMLScalarStyle;
    function TidiestStyle(const AEvent: TYAMLEvent; const AFacts: TScalarFacts): TYAMLScalarStyle;
    function PlainMeansString(const AValue: string): Boolean;
    procedure WriteScalar(const AEvent: TYAMLEvent; APlace: TPlace; AParent: Integer);
    function CanFoldAt(const AValue: string; AIndex: SizeInt; AIndent: Integer): Boolean;
    procedure WritePlain(const AValue: string; AIndent: Integer);
    procedure WriteSingleQuoted(const AValue: string; AIndent: Integer);
    procedure WriteDoubleQuoted(const AValue: string; AIndent: Integer);
    procedure WriteBlockScalar(const AValue: string; ALiteral: Boolean; AIndent, AIndicator: Integer);

    { Tags }
    procedure SetHandles(const ADirectives: TYAMLTagDirectives);
    function TagText(const ATag: string): string;
  public
    { Creates an emitter with DefaultYAMLEmitOptions }
    constructor Create; overload;
    { Creates an emitter
      @param AOptions Layout and style options }
    constructor Create(const AOptions: TYAMLEmitOptions); overload;
    { Writes UTF-8 to the caller's stream at each DOCUMENT-END.
      @param ADestination The open output stream, starting at its current position
      @param AOptions Layout and style options
      @raises EYAMLEmitterException if the destination is nil
      @note The caller owns the stream. If a write fails, it may contain part of
        the current document. Discard the emitter after the failed write. }
    constructor Create(ADestination: TStream; const AOptions: TYAMLEmitOptions); overload;
    { Takes the next event. Documents are written when their DOCUMENT-END arrives
      @param AEvent The event
      @raises EYAMLEmitterException if the event cannot come next, or a scalar
        holds invalid UTF-8, or an anchor name is invalid }
    procedure Emit(const AEvent: TYAMLEvent);
    { The YAML written so far. Returns an empty string when writing to a stream. }
    function Text: string;
    { The options in use }
    property Options: TYAMLEmitOptions read FOptions;
  end;

{ Writes a complete event stream as YAML
  @param AEvents STREAM-START, documents, STREAM-END
  @returns The YAML text
  @raises EYAMLEmitterException if the events do not form a valid stream }
function EmitYAMLEvents(const AEvents: array of TYAMLEvent): string; overload;

{ Writes a complete event stream as YAML
  @param AEvents STREAM-START, documents, STREAM-END
  @param AOptions Layout and style options
  @returns The YAML text
  @raises EYAMLEmitterException if the events do not form a valid stream }
function EmitYAMLEvents(const AEvents: array of TYAMLEvent;
  const AOptions: TYAMLEmitOptions): string; overload;

implementation

uses
  SysUtils, YAML.Resolver;

const
  { YAML limits implicit (simple) keys to 1024 characters }
  MaxSimpleKeyWidth = 1024;
  FlowIndicators = [',', '[', ']', '{', '}'];
  Blanks = [' ', #9];
  BlanksAndBreak = [' ', #9, #10];
  { Characters that cannot start a plain scalar }
  PlainForbiddenFirst = ['#', ',', '[', ']', '{', '}', '&', '*', '!', '|', '>',
    '''', '"', '%', '@', '`'];
  { Characters written as is in a tag; the rest are %-escaped }
  ShorthandTagChars = ['0'..'9', 'A'..'Z', 'a'..'z', '-', '#', ';', '/', '?', ':',
    '@', '&', '=', '+', '$', '_', '.', '~', '*', '''', '(', ')'];
  VerbatimTagChars = ShorthandTagChars + [',', '!', '[', ']'];

{ ---------------------------------------------------------------------------
  Helpers
  --------------------------------------------------------------------------- }

function Larger(A, B: Integer): Integer; inline;
begin
  if A > B then
    Result := A
  else
    Result := B;
end;

function EventName(AKind: TYAMLEventKind): string;
begin
  case AKind of
    yevStreamStart: Result := 'STREAM-START';
    yevStreamEnd: Result := 'STREAM-END';
    yevDocumentStart: Result := 'DOCUMENT-START';
    yevDocumentEnd: Result := 'DOCUMENT-END';
    yevAlias: Result := 'ALIAS';
    yevScalar: Result := 'SCALAR';
    yevSequenceStart: Result := 'SEQUENCE-START';
    yevSequenceEnd: Result := 'SEQUENCE-END';
    yevMappingStart: Result := 'MAPPING-START';
    yevMappingEnd: Result := 'MAPPING-END';
  else
    Result := '?';
  end;
end;

{ Decodes the UTF-8 sequence at AText[AIndex]
  @returns Its length in bytes, or 0 if it is not valid UTF-8 }
function DecodeUTF8(const AText: string; AIndex: SizeInt; out ACodePoint: Cardinal): Integer;
var
  Lead, Next: Byte;
  Need, K: Integer;
  Smallest: Cardinal;
begin
  ACodePoint := 0;
  Lead := Ord(AText[AIndex]);
  if Lead < $80 then
  begin
    ACodePoint := Lead;
    Exit(1);
  end;
  if (Lead and $E0) = $C0 then
  begin
    Need := 1;
    ACodePoint := Lead and $1F;
    Smallest := $80;
  end
  else if (Lead and $F0) = $E0 then
  begin
    Need := 2;
    ACodePoint := Lead and $0F;
    Smallest := $800;
  end
  else if (Lead and $F8) = $F0 then
  begin
    Need := 3;
    ACodePoint := Lead and $07;
    Smallest := $10000;
  end
  else
    Exit(0);
  if AIndex + Need > Length(AText) then
    Exit(0);
  for K := 1 to Need do
  begin
    Next := Ord(AText[AIndex + K]);
    if (Next and $C0) <> $80 then
      Exit(0);
    ACodePoint := (ACodePoint shl 6) or (Next and $3F);
  end;
  if (ACodePoint < Smallest) or (ACodePoint > $10FFFF) or
    ((ACodePoint >= $D800) and (ACodePoint <= $DFFF)) then
    Exit(0);
  Result := Need + 1;
end;

{ Byte length of the (already validated) UTF-8 sequence starting at AText[AIndex] }
function CharSize(const AText: string; AIndex: SizeInt): Integer; inline;
var
  Lead: Byte;
begin
  Lead := Ord(AText[AIndex]);
  if Lead < $C0 then
    Result := 1
  else if Lead < $E0 then
    Result := 2
  else if Lead < $F0 then
    Result := 3
  else
    Result := 4;
end;

{ Non-ASCII code points that only a double-quoted scalar can hold: controls,
  non-characters, the byte order mark, and NEL, LS, PS (line breaks in YAML 1.1) }
function NeedsEscape(ACodePoint: Cardinal): Boolean;
begin
  Result := (ACodePoint < $A0) or (ACodePoint = $2028) or (ACodePoint = $2029) or
    (ACodePoint = $FEFF) or (ACodePoint = $FFFE) or (ACodePoint = $FFFF);
end;

function EscapeTag(const AText: string; const AAllowed: TSysCharSet): string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(AText) do
    if AText[I] in AAllowed then
      Result := Result + AText[I]
    else
      Result := Result + '%' + IntToHex(Ord(AText[I]), 2);
end;

{ Text that would read as a document marker at the start of a line }
function StartsLikeMarker(const AText: string): Boolean;
begin
  Result := ((Copy(AText, 1, 3) = '---') or (Copy(AText, 1, 3) = '...')) and
    ((Length(AText) = 3) or (AText[4] in BlanksAndBreak));
end;

procedure CheckAnchor(const AName: string);
var
  I: Integer;
begin
  if AName = '' then
    raise EYAMLEmitterException.Create('an anchor or alias name is empty');
  for I := 1 to Length(AName) do
    if (AName[I] <= ' ') or (AName[I] = #127) or (AName[I] in FlowIndicators) then
      raise EYAMLEmitterException.CreateFmt(
        'anchor name ''%s'' holds a space, control or flow indicator character', [AName]);
end;

{ ---------------------------------------------------------------------------
  Creating and collecting events
  --------------------------------------------------------------------------- }

constructor TYAMLEmitter.Create;
begin
  Create(DefaultYAMLEmitOptions);
end;

constructor TYAMLEmitter.Create(const AOptions: TYAMLEmitOptions);
begin
  inherited Create;
  FOptions := AOptions;
  FIndent := AOptions.Indent;
  if FIndent < 2 then
    FIndent := 2
  else if FIndent > 9 then
    FIndent := 9;
  FLineStart := True;
  FWhitespace := True;
  FLastEndImplicit := False;
end;

constructor TYAMLEmitter.Create(ADestination: TStream; const AOptions: TYAMLEmitOptions);
begin
  Create(AOptions);
  if ADestination = nil then
    raise EYAMLEmitterException.Create('output stream must be assigned');
  FDestination := ADestination;
end;

function TYAMLEmitter.Text: string;
begin
  if FDestination <> nil then
    Exit('');
  Result := FOut.Text;
end;

procedure TYAMLEmitter.Fail(const AEvent: TYAMLEvent; const AExpected: string);
begin
  raise EYAMLEmitterException.CreateFmt('unexpected %s event; expected %s',
    [EventName(AEvent.Kind), AExpected]);
end;

procedure TYAMLEmitter.Emit(const AEvent: TYAMLEvent);
begin
  case FState of
    esStreamStart:
      if AEvent.Kind = yevStreamStart then
        FState := esStream
      else
        Fail(AEvent, 'STREAM-START');
    esStream:
      case AEvent.Kind of
        yevDocumentStart: StartDocument(AEvent);
        yevStreamEnd: FState := esDone;
      else
        Fail(AEvent, 'DOCUMENT-START or STREAM-END');
      end;
    esDocument:
      AddDocumentEvent(AEvent);
    esDone:
      Fail(AEvent, 'no more events after STREAM-END');
    esFailed:
      Fail(AEvent, 'a new emitter after a failed document write');
  end;
end;

procedure TYAMLEmitter.StartDocument(const AEvent: TYAMLEvent);
begin
  FEventCount := 0;
  FOpenCount := 0;
  FHasRoot := False;
  Append(AEvent);
  FState := esDocument;
end;

function TYAMLEmitter.Append(const AEvent: TYAMLEvent): Integer;
begin
  if FEventCount = Length(FEvents) then
  begin
    SetLength(FEvents, Larger(64, 2 * FEventCount));
    SetLength(FEnds, Length(FEvents));
  end;
  FEvents[FEventCount] := AEvent;
  FEnds[FEventCount] := FEventCount;
  Result := FEventCount;
  Inc(FEventCount);
end;

procedure TYAMLEmitter.AddDocumentEvent(const AEvent: TYAMLEvent);
var
  Index: Integer;
  Opening: TYAMLEventKind;
begin
  case AEvent.Kind of
    yevScalar, yevAlias, yevSequenceStart, yevMappingStart:
      begin
        if (FOpenCount = 0) and FHasRoot then
          Fail(AEvent, 'DOCUMENT-END (a document has one root node)');
        if (AEvent.Anchor <> '') or (AEvent.Kind = yevAlias) then
          CheckAnchor(AEvent.Anchor);
        if FOpenCount > 0 then
          Inc(FOpen[FOpenCount - 1].Children);
        Index := Append(AEvent);
        if AEvent.Kind in [yevSequenceStart, yevMappingStart] then
        begin
          if FOpenCount = Length(FOpen) then
            SetLength(FOpen, Larger(16, 2 * FOpenCount));
          FOpen[FOpenCount].Start := Index;
          FOpen[FOpenCount].Children := 0;
          Inc(FOpenCount);
        end
        else if FOpenCount = 0 then
          FHasRoot := True;
      end;
    yevSequenceEnd, yevMappingEnd:
      begin
        if AEvent.Kind = yevSequenceEnd then
          Opening := yevSequenceStart
        else
          Opening := yevMappingStart;
        if (FOpenCount = 0) or (FEvents[FOpen[FOpenCount - 1].Start].Kind <> Opening) then
          Fail(AEvent, 'a node or the end of the open collection');
        if (AEvent.Kind = yevMappingEnd) and Odd(FOpen[FOpenCount - 1].Children) then
          Fail(AEvent, 'a value for the last mapping key');
        Index := Append(AEvent);
        FEnds[FOpen[FOpenCount - 1].Start] := Index;
        Dec(FOpenCount);
        if FOpenCount = 0 then
          FHasRoot := True;
      end;
    yevDocumentEnd:
      begin
        if FOpenCount > 0 then
          Fail(AEvent, 'the end of the open collection');
        if not FHasRoot then
          Fail(AEvent, 'the document''s root node');
        Append(AEvent);
        if FDestination <> nil then
          FState := esFailed;
        WriteDocument;
        if FDestination <> nil then
          FlushDocument;
        FEventCount := 0;
        FState := esStream;
      end;
  else
    Fail(AEvent, 'a node or DOCUMENT-END');
  end;
end;

procedure TYAMLEmitter.FlushDocument;
var
  DocumentText: string;
  I: Integer;
begin
  DocumentText := FOut.Text;
  if DocumentText <> '' then
    FDestination.WriteBuffer(DocumentText[1], Length(DocumentText));
  FOut.Clear;
  for I := 0 to FEventCount - 1 do
    FEvents[I] := Default(TYAMLEvent);
end;

{ ---------------------------------------------------------------------------
  Output primitives. Every character goes through PutBytes or PadTo, which keep
  the column and the separation flags up to date.
  --------------------------------------------------------------------------- }

procedure TYAMLEmitter.PutBytes(const AText: string; AStart, ACount: SizeInt);
var
  I: SizeInt;
begin
  if ACount <= 0 then
    Exit;
  FOut.AddBytes(AText, AStart, ACount);
  for I := AStart to AStart + ACount - 1 do
    if (Ord(AText[I]) and $C0) <> $80 then
      Inc(FColumn);
  FLineStart := False;
  FWhitespace := AText[AStart + ACount - 1] = ' ';
  FAfterName := False;
end;

procedure TYAMLEmitter.Put(const AText: string);
begin
  PutBytes(AText, 1, Length(AText));
end;

procedure TYAMLEmitter.PutChar(AChar: Char);
begin
  FOut.Add(AChar);
  Inc(FColumn);
  FLineStart := False;
  FWhitespace := AChar = ' ';
  FAfterName := False;
end;

procedure TYAMLEmitter.PutBreak;
begin
  FOut.Add(#10);
  FColumn := 0;
  FLineStart := True;
  FWhitespace := True;
  FAfterName := False;
end;

{ Writes spaces up to AColumn }
procedure TYAMLEmitter.PadTo(AColumn: Integer);
begin
  while FColumn < AColumn do
  begin
    FOut.Add(' ');
    Inc(FColumn);
    FWhitespace := True;
  end;
end;

{ Moves to column AIndent of a new line. Stays on the current line if it holds
  only indentation that does not pass AIndent }
procedure TYAMLEmitter.NewLine(AIndent: Integer);
begin
  if not FLineStart or (FColumn > AIndent) then
    PutBreak;
  PadTo(AIndent);
end;

{ Writes the space that separates two tokens, unless one is already there }
procedure TYAMLEmitter.Separate;
begin
  if not FWhitespace then
    PutChar(' ');
end;

procedure TYAMLEmitter.PutLine(const AText: string);
begin
  NewLine(0);
  Put(AText);
  PutBreak;
end;

function TYAMLEmitter.SaveOutput: TOutputMark;
begin
  Result.Length := FOut.Length;
  Result.Column := FColumn;
  Result.LineStart := FLineStart;
  Result.Whitespace := FWhitespace;
  Result.AfterName := FAfterName;
end;

procedure TYAMLEmitter.RestoreOutput(const AMark: TOutputMark);
begin
  FOut.Truncate(AMark.Length);
  FColumn := AMark.Column;
  FLineStart := AMark.LineStart;
  FWhitespace := AMark.Whitespace;
  FAfterName := AMark.AfterName;
end;

{ ---------------------------------------------------------------------------
  Documents
  --------------------------------------------------------------------------- }

procedure TYAMLEmitter.WriteDocument;
var
  Start, Root: TYAMLEvent;
  HasDirectives, BareEmpty, Explicit: Boolean;
  I, Index: Integer;
begin
  Start := FEvents[0];
  Root := FEvents[1];
  SetHandles(Start.TagDirectives);
  HasDirectives := (Start.VersionMajor > 0) or (Length(Start.TagDirectives) > 0);

  { Directives may only follow an explicit document end }
  if HasDirectives and (FDocumentCount > 0) and FLastEndImplicit then
    PutLine('...');
  if Start.VersionMajor > 0 then
    PutLine(Format('%%YAML %d.%d', [Start.VersionMajor, Start.VersionMinor]));
  for I := 0 to High(Start.TagDirectives) do
    PutLine('%TAG ' + Start.TagDirectives[I].Handle + ' ' +
      EscapeTag(Start.TagDirectives[I].Prefix, VerbatimTagChars));

  { '---' is needed after directives, after a document without '...', and for
    an empty document, which would otherwise leave no trace }
  BareEmpty := (Root.Kind = yevScalar) and (Root.Value = '') and (Root.Style = yssPlain) and
    (Root.Anchor = '') and (Root.Tag = '');
  Explicit := not Start.Implicit or HasDirectives or BareEmpty or
    ((FDocumentCount > 0) and FLastEndImplicit);
  if Explicit then
    Put('---');

  { A plain root that looks like a marker cannot start the line: indent it }
  if not Explicit and FOptions.PreserveStyle and (Root.Kind = yevScalar) and
    (Root.Style = yssPlain) and (Root.Anchor = '') and (Root.Tag = '') and
    StartsLikeMarker(Root.Value) then
    PadTo(1);
  Index := 1;
  WriteNode(Index, plRoot, -FIndent);
  if not FLineStart then
    PutBreak;

  if not FEvents[FEventCount - 1].Implicit then
    PutLine('...');
  FLastEndImplicit := FEvents[FEventCount - 1].Implicit;
  Inc(FDocumentCount);
end;

{ ---------------------------------------------------------------------------
  Nodes. AParent is the column of the enclosing block collection (-Indent at
  the root); nested block content goes one Indent further.
  --------------------------------------------------------------------------- }

procedure TYAMLEmitter.WriteNode(var AIndex: Integer; APlace: TPlace; AParent: Integer);
begin
  case FEvents[AIndex].Kind of
    yevAlias:
      begin
        Separate;
        Put('*' + FEvents[AIndex].Anchor);
        FAfterName := True;
        Inc(AIndex);
      end;
    yevScalar:
      begin
        WriteScalar(FEvents[AIndex], APlace, AParent);
        Inc(AIndex);
      end;
    yevSequenceStart, yevMappingStart:
      WriteCollection(AIndex, APlace, AParent);
  end;
end;

{ Writes '&anchor' and the tag. Returns True if anything was written }
function TYAMLEmitter.WriteProperties(const AEvent: TYAMLEvent): Boolean;
begin
  Result := False;
  if AEvent.Anchor <> '' then
  begin
    Separate;
    Put('&' + AEvent.Anchor);
    FAfterName := True;
    Result := True;
  end;
  if AEvent.Tag <> '' then
  begin
    Separate;
    Put(TagText(AEvent.Tag));
    FAfterName := True;
    Result := True;
  end;
end;

{ Empty collections, collections inside flow ones and simple keys are always
  flow; others follow the event when preserving style }
function TYAMLEmitter.WritesAsFlow(AIndex: Integer; APlace: TPlace): Boolean;
begin
  Result := (FEnds[AIndex] = AIndex + 1) or (APlace in [plFlowItem, plFlowKey, plFlowValue]) or
    (FSingleLine > 0) or (FOptions.PreserveStyle and FEvents[AIndex].Flow);
end;

procedure TYAMLEmitter.WriteCollection(var AIndex: Integer; APlace: TPlace; AParent: Integer);
var
  IsSequence, HasProperties, Inline: Boolean;
  Column: Integer;
begin
  IsSequence := FEvents[AIndex].Kind = yevSequenceStart;
  if WritesAsFlow(AIndex, APlace) then
  begin
    WriteProperties(FEvents[AIndex]);
    Separate;
    if IsSequence then
      WriteFlowSequence(AIndex, AParent)
    else
      WriteFlowMapping(AIndex, AParent);
    Exit;
  end;

  if APlace = plRoot then
    Column := 0
  else if APlace in [plSequenceItem, plExplicitEntry] then
    Column := AParent + 2  // just after '- ', '? ' or ': '
  else if IsSequence and not FOptions.IndentSequences then
    Column := AParent
  else
    Column := AParent + FIndent;

  { After '- ', '? ' or ': ' the first entry can share the line ("- key: value"),
    unless properties are there: they belong to the collection, not its first entry }
  HasProperties := WriteProperties(FEvents[AIndex]);
  Inline := (APlace in [plSequenceItem, plExplicitEntry]) and not HasProperties;
  if Inline then
    PadTo(Column);

  if IsSequence then
    WriteBlockSequence(AIndex, Column, Inline)
  else
    WriteBlockMapping(AIndex, Column, Inline);
end;

procedure TYAMLEmitter.WriteBlockSequence(var AIndex: Integer; AColumn: Integer; AInline: Boolean);
var
  First: Boolean;
begin
  Inc(AIndex);
  First := True;
  while FEvents[AIndex].Kind <> yevSequenceEnd do
  begin
    if not (First and AInline) then
      NewLine(AColumn);
    PutChar('-');
    WriteNode(AIndex, plSequenceItem, AColumn);
    First := False;
  end;
  Inc(AIndex);
end;

procedure TYAMLEmitter.WriteBlockMapping(var AIndex: Integer; AColumn: Integer; AInline: Boolean);
var
  First: Boolean;
begin
  Inc(AIndex);
  First := True;
  while FEvents[AIndex].Kind <> yevMappingEnd do
  begin
    if not (First and AInline) then
      NewLine(AColumn);
    if TryWriteSimpleKey(AIndex, plMappingKey, AColumn) then
    begin
      PutChar(':');
      WriteNode(AIndex, plMappingValue, AColumn);
    end
    else
    begin
      { Complex key: '? key' on its own line(s), then ': value' }
      PutChar('?');
      WriteNode(AIndex, plExplicitEntry, AColumn);
      NewLine(AColumn);
      PutChar(':');
      WriteNode(AIndex, plExplicitEntry, AColumn);
    end;
    First := False;
  end;
  Inc(AIndex);
end;

{ Writes the key on one line. Returns False, writing nothing, if it cannot be a
  simple key: a block collection, or wider than 1024 characters }
function TYAMLEmitter.TryWriteSimpleKey(var AIndex: Integer; APlace: TPlace;
  AParent: Integer): Boolean;
var
  Mark: TOutputMark;
  Index: Integer;
  Facts: TScalarFacts;
  Open: TPlace;
begin
  if (FEvents[AIndex].Kind in [yevSequenceStart, yevMappingStart]) and
    not WritesAsFlow(AIndex, APlace) then
    Exit(False);
  { Keep a key's style: use the complex form if only that can hold it (a block
    scalar or multi-line key) }
  if FOptions.PreserveStyle and (FEvents[AIndex].Kind = yevScalar) then
  begin
    Facts := AnalyzeScalar(FEvents[AIndex].Value);
    if APlace = plFlowKey then
      Open := plFlowItem
    else
      Open := plExplicitEntry;
    if (ChooseStyle(FEvents[AIndex], APlace, Facts) <> FEvents[AIndex].Style) and
      (ChooseStyle(FEvents[AIndex], Open, Facts) = FEvents[AIndex].Style) then
      Exit(False);
  end;
  Mark := SaveOutput;
  Index := AIndex;
  Inc(FSingleLine);
  try
    WriteNode(Index, APlace, AParent);
  finally
    Dec(FSingleLine);
  end;
  if FColumn - Mark.Column > MaxSimpleKeyWidth then
  begin
    RestoreOutput(Mark);
    Exit(False);
  end;
  { '*a:' would read as the alias 'a:' }
  if FAfterName then
    PutChar(' ');
  AIndex := Index;
  Result := True;
end;

procedure TYAMLEmitter.WriteFlowSequence(var AIndex: Integer; AParent: Integer);
var
  Indent: Integer;
  First: Boolean;
begin
  Indent := Larger(AParent + FIndent, FIndent);
  PutChar('[');
  FWhitespace := True;
  Inc(AIndex);
  First := True;
  while FEvents[AIndex].Kind <> yevSequenceEnd do
  begin
    if not First then
      FlowSeparator(Indent, NodeWidth(AIndex));
    WriteNode(AIndex, plFlowItem, AParent);
    First := False;
  end;
  PutChar(']');
  Inc(AIndex);
end;

procedure TYAMLEmitter.WriteFlowMapping(var AIndex: Integer; AParent: Integer);
var
  Indent: Integer;
  First: Boolean;
begin
  Indent := Larger(AParent + FIndent, FIndent);
  PutChar('{');
  FWhitespace := True;
  Inc(AIndex);
  First := True;
  while FEvents[AIndex].Kind <> yevMappingEnd do
  begin
    if not First then
      FlowSeparator(Indent, NodeWidth(AIndex) + 2 + NodeWidth(FEnds[AIndex] + 1));
    if not TryWriteSimpleKey(AIndex, plFlowKey, AParent) then
    begin
      PutChar('?');
      WriteNode(AIndex, plFlowItem, AParent);
      Separate;
    end;
    PutChar(':');
    WriteNode(AIndex, plFlowValue, AParent);
    First := False;
  end;
  PutChar('}');
  Inc(AIndex);
end;

{ Writes ',' and then a space, or a line break if ', ' and the next entry (with
  the ',' or bracket after it) would pass the line width }
procedure TYAMLEmitter.FlowSeparator(AIndent, ANextWidth: Integer);
begin
  PutChar(',');
  if (FSingleLine = 0) and (FOptions.LineWidth > 0) and (FColumn > AIndent + 1) and
    (FColumn + 2 + ANextWidth > FOptions.LineWidth) then
    NewLine(AIndent)
  else
    PutChar(' ');
end;

{ Rough width of a node for line wrapping; collections count as one character
  because they wrap on their own }
function TYAMLEmitter.NodeWidth(AIndex: Integer): Integer;
begin
  case FEvents[AIndex].Kind of
    yevScalar: Result := Length(FEvents[AIndex].Value);
    yevAlias: Result := Length(FEvents[AIndex].Anchor) + 1;
  else
    Result := 1;
  end;
  if (FEvents[AIndex].Kind <> yevAlias) and (FEvents[AIndex].Anchor <> '') then
    Inc(Result, Length(FEvents[AIndex].Anchor) + 2);
  if FEvents[AIndex].Tag <> '' then
    Inc(Result, Length(TagText(FEvents[AIndex].Tag)) + 1);
end;

{ ---------------------------------------------------------------------------
  Scalars: which styles fit
  --------------------------------------------------------------------------- }

function TYAMLEmitter.AnalyzeScalar(const AValue: string): TScalarFacts;
var
  Len, I: SizeInt;
  Size: Integer;
  CodePoint: Cardinal;
  C: Char;
  Special, FlowIndicator, BlockIndicator, EndIndicator: Boolean;
  LeadingWhite, TrailingWhite, LeadingBreak, TrailingBreak: Boolean;
  SpaceBreak, BreakSpace, Multiline: Boolean;

  procedure BothIndicators;
  begin
    FlowIndicator := True;
    BlockIndicator := True;
  end;

  { True if the character after AIndex can follow ':' or a leading '?' / '-' in
    plain text. At the end it depends on what follows the scalar: EndIndicator }
  function SafeAfter(AIndex: SizeInt; AInFlow: Boolean): Boolean;
  begin
    if AIndex = Len then
    begin
      EndIndicator := True;
      Exit(True);
    end;
    Result := not (AValue[AIndex + 1] in BlanksAndBreak) and
      not (AInFlow and (AValue[AIndex + 1] in FlowIndicators));
  end;

begin
  Result := Default(TScalarFacts);
  Len := Length(AValue);
  if Len = 0 then
  begin
    Result.BlockPlain := True;
    Result.FlowPlain := True;
    Result.SingleQuoted := True;
    Result.Block := True;
    Exit;
  end;

  Special := False;
  FlowIndicator := False;
  BlockIndicator := False;
  EndIndicator := False;
  LeadingWhite := False;
  TrailingWhite := False;
  LeadingBreak := False;
  TrailingBreak := False;
  SpaceBreak := False;
  BreakSpace := False;
  Multiline := False;

  { The first character: indicators and document markers }
  C := AValue[1];
  if C in PlainForbiddenFirst then
    BothIndicators
  else if C in ['?', ':', '-'] then
  begin
    if not SafeAfter(1, False) then
      BlockIndicator := True;
    if not SafeAfter(1, True) then
      FlowIndicator := True;
  end;
  Result.MarkerLike := StartsLikeMarker(AValue);

  I := 1;
  while I <= Len do
  begin
    C := AValue[I];
    Size := 1;
    if Ord(C) >= $80 then
    begin
      Size := DecodeUTF8(AValue, I, CodePoint);
      if Size = 0 then
        raise EYAMLEmitterException.CreateFmt(
          'a scalar holds invalid UTF-8 at byte %d: %s', [I, Copy(AValue, 1, 40)]);
      if NeedsEscape(CodePoint) then
        Special := True;
    end
    else if ((C < ' ') and not (C in [#9, #10])) or (C = #127) then
      Special := True
    else
    begin
      { Indicators inside the text }
      if I > 1 then
        case C of
          ',', '[', ']', '{', '}':
            FlowIndicator := True;
          ':':
            begin
              if not SafeAfter(I, False) then
                BlockIndicator := True;
              if not SafeAfter(I, True) then
                FlowIndicator := True;
            end;
          '#':
            if AValue[I - 1] in BlanksAndBreak then
              BothIndicators;
        end;

      { White space next to the ends and to line breaks }
      if C = #9 then
        Result.HasTab := True;
      if C in Blanks then
      begin
        if I = 1 then
          LeadingWhite := True;
        if I = Len then
          TrailingWhite := True;
        if (I > 1) and (AValue[I - 1] = #10) then
          BreakSpace := True;
        if (I < Len) and (AValue[I + 1] = #10) then
          SpaceBreak := True;
      end
      else if C = #10 then
      begin
        Multiline := True;
        if I = 1 then
          LeadingBreak := True;
        if I = Len then
          TrailingBreak := True;
      end;
    end;
    Inc(I, Size);
  end;

  Result.Multiline := Multiline;
  Result.BlockPlain := not (Special or BlockIndicator or LeadingWhite or TrailingWhite or
    LeadingBreak or TrailingBreak or SpaceBreak or BreakSpace);
  Result.FlowPlain := not (Special or FlowIndicator or LeadingWhite or TrailingWhite or
    LeadingBreak or TrailingBreak or SpaceBreak or BreakSpace);
  Result.BlockKeyPlain := not (Special or BlockIndicator or LeadingWhite or TrailingWhite or
    Multiline);
  Result.FlowKeyPlain := not (Special or FlowIndicator or LeadingWhite or TrailingWhite or
    Multiline);
  Result.BlockPlain := Result.BlockPlain and not EndIndicator;
  Result.FlowPlain := Result.FlowPlain and not EndIndicator;
  { Quoted scalars drop white space around line breaks }
  Result.SingleQuoted := not (Special or SpaceBreak or BreakSpace);
  Result.Block := not Special;
  Result.TidyBlock := not (Special or TrailingWhite or SpaceBreak);
end;

{ True if the schema reads AValue, written plain, as a string }
function TYAMLEmitter.PlainMeansString(const AValue: string): Boolean;
var
  Kind: TYAMLScalarKind;
begin
  Result := ResolveYAMLScalar(AValue, yssPlain, '', FOptions.Schema, Kind) and
    (Kind = yskString);
end;

function TYAMLEmitter.ChooseStyle(const AEvent: TYAMLEvent; APlace: TPlace;
  const AFacts: TScalarFacts): TYAMLScalarStyle;
var
  InKey, InFlow, PlainFits: Boolean;
begin
  InKey := (APlace in [plMappingKey, plFlowKey]) or (FSingleLine > 0);
  InFlow := APlace in [plFlowItem, plFlowKey, plFlowValue];

  if FOptions.PreserveStyle and (AEvent.Style <> yssAny) then
    Result := AEvent.Style
  else
    Result := TidiestStyle(AEvent, AFacts);

  { Fall back to a style that can hold the text here }
  if (Result in [yssLiteral, yssFolded]) and (InKey or InFlow or not AFacts.Block) then
    Result := yssDoubleQuoted;

  if Result = yssPlain then
  begin
    if AEvent.Value = '' then
      { Nothing marks an empty item in [ ], unless it has properties }
      PlainFits := (APlace <> plFlowItem) or (AEvent.Anchor <> '') or (AEvent.Tag <> '')
    else if InKey and AFacts.Multiline then
      PlainFits := False
    else if AFacts.MarkerLike and (FColumn = 0) and (AEvent.Anchor = '') and (AEvent.Tag = '') and
      not ((APlace = plMappingKey) and (Length(AEvent.Value) = 3)) then
      PlainFits := False  // '--- x' or '...' at the start of a line; '---:' is fine
    else if APlace = plMappingKey then
      PlainFits := AFacts.BlockKeyPlain
    else if APlace = plFlowKey then
      PlainFits := AFacts.FlowKeyPlain
    else if InFlow then
      PlainFits := AFacts.FlowPlain
    else
      PlainFits := AFacts.BlockPlain;
    if PlainFits then
      Exit;
    if AFacts.Multiline and AFacts.TidyBlock and not AFacts.HasTab and not (InKey or InFlow) then
      Exit(yssLiteral);
    if AFacts.HasTab then
      Exit(yssDoubleQuoted);
    Result := yssSingleQuoted;
  end;

  if (Result = yssSingleQuoted) and (not AFacts.SingleQuoted or (InKey and AFacts.Multiline)) then
    Result := yssDoubleQuoted;
end;

{ The style a person would pick: | for multi-line text, "..." if a tab would
  hide in the text, plain if that keeps the meaning, else 'single' }
function TYAMLEmitter.TidiestStyle(const AEvent: TYAMLEvent;
  const AFacts: TScalarFacts): TYAMLScalarStyle;
begin
  if AFacts.HasTab then
    Result := yssDoubleQuoted
  else if AFacts.Multiline and AFacts.TidyBlock then
    Result := yssLiteral
  else if (AEvent.Style = yssPlain) or (AEvent.Tag <> '') or PlainMeansString(AEvent.Value) then
    Result := yssPlain
  else
    Result := yssSingleQuoted;
end;

{ ---------------------------------------------------------------------------
  Scalars: writing
  --------------------------------------------------------------------------- }

procedure TYAMLEmitter.WriteScalar(const AEvent: TYAMLEvent; APlace: TPlace; AParent: Integer);
var
  Facts: TScalarFacts;
  Style: TYAMLScalarStyle;
  Indent, Base: Integer;
begin
  Facts := AnalyzeScalar(AEvent.Value);
  Style := ChooseStyle(AEvent, APlace, Facts);
  WriteProperties(AEvent);
  if (Style = yssPlain) and (AEvent.Value = '') then
    Exit;
  Separate;
  { Continuation lines and block content go one level deeper than the parent }
  Indent := Larger(AParent + FIndent, FIndent);
  case Style of
    yssPlain: WritePlain(AEvent.Value, Indent);
    yssSingleQuoted: WriteSingleQuoted(AEvent.Value, Indent);
    yssDoubleQuoted: WriteDoubleQuoted(AEvent.Value, Indent);
    yssLiteral, yssFolded:
      begin
        { An indentation indicator counts from the parent's column; the root's is -1 }
        Base := Larger(AParent, -1);
        if Indent - Base > 9 then
          Indent := Base + 9;
        WriteBlockScalar(AEvent.Value, Style = yssLiteral, Indent, Indent - Base);
      end;
  end;
end;

{ True if the single space at AValue[AIndex] can become a line break: the line
  is past the width, or the next word would take it there }
function TYAMLEmitter.CanFoldAt(const AValue: string; AIndex: SizeInt; AIndent: Integer): Boolean;
var
  Word: SizeInt;
begin
  Result := False;
  if (FSingleLine > 0) or (FOptions.LineWidth <= 0) or (FColumn <= AIndent) or
    (AIndex <= 1) or (AIndex >= Length(AValue)) or (AValue[AIndex - 1] in BlanksAndBreak) or
    (AValue[AIndex + 1] in BlanksAndBreak) then
    Exit;
  Word := AIndex + 1;
  while (Word <= Length(AValue)) and not (AValue[Word] in BlanksAndBreak) do
    Inc(Word);
  Result := FColumn + 1 + (Word - AIndex - 1) > FOptions.LineWidth;
end;

{ Plain and single-quoted text fold line breaks into spaces when read, so a
  break in the value is written as an empty line }
procedure TYAMLEmitter.WritePlain(const AValue: string; AIndent: Integer);
var
  I: SizeInt;
  Size: Integer;
  Breaks: Boolean;
begin
  Breaks := False;
  I := 1;
  while I <= Length(AValue) do
  begin
    Size := 1;
    case AValue[I] of
      ' ':
        if CanFoldAt(AValue, I, AIndent) then
          NewLine(AIndent)
        else
          PutChar(' ');
      #10:
        begin
          if not Breaks then
            PutBreak;
          PutBreak;
          Breaks := True;
        end;
    else
      if Breaks then
        NewLine(AIndent);
      Size := CharSize(AValue, I);
      PutBytes(AValue, I, Size);
      Breaks := False;
    end;
    Inc(I, Size);
  end;
end;

procedure TYAMLEmitter.WriteSingleQuoted(const AValue: string; AIndent: Integer);
var
  I: SizeInt;
  Size: Integer;
  Breaks: Boolean;
begin
  PutChar('''');
  Breaks := False;
  I := 1;
  while I <= Length(AValue) do
  begin
    Size := 1;
    case AValue[I] of
      ' ':
        if CanFoldAt(AValue, I, AIndent) then
          NewLine(AIndent)
        else
          PutChar(' ');
      #10:
        begin
          if not Breaks then
            PutBreak;
          PutBreak;
          Breaks := True;
        end;
    else
      if Breaks then
        NewLine(AIndent);
      if AValue[I] = '''' then
        Put('''''')
      else
      begin
        Size := CharSize(AValue, I);
        PutBytes(AValue, I, Size);
      end;
      Breaks := False;
    end;
    Inc(I, Size);
  end;
  if Breaks then
    NewLine(AIndent);
  PutChar('''');
end;

procedure TYAMLEmitter.WriteDoubleQuoted(const AValue: string; AIndent: Integer);
var
  I: SizeInt;
  Size: Integer;
  CodePoint: Cardinal;
  C: Char;
begin
  PutChar('"');
  I := 1;
  while I <= Length(AValue) do
  begin
    C := AValue[I];
    Size := 1;
    if Ord(C) >= $80 then
    begin
      Size := DecodeUTF8(AValue, I, CodePoint);
      if not NeedsEscape(CodePoint) then
        PutBytes(AValue, I, Size)
      else
        case CodePoint of
          $85: Put('\N');
          $2028: Put('\L');
          $2029: Put('\P');
        else
          if CodePoint <= $FF then
            Put('\x' + IntToHex(CodePoint, 2))
          else
            Put('\u' + IntToHex(CodePoint, 4));
        end;
    end
    else
      case C of
        ' ':
          if CanFoldAt(AValue, I, AIndent) then
            NewLine(AIndent)
          else
            PutChar(' ');
        '"': Put('\"');
        '\': Put('\\');
        #0: Put('\0');
        #7: Put('\a');
        #8: Put('\b');
        #9: Put('\t');
        #10: Put('\n');
        #11: Put('\v');
        #12: Put('\f');
        #13: Put('\r');
        #27: Put('\e');
        #1..#6, #14..#26, #28..#31, #127:
          Put('\x' + IntToHex(Ord(C), 2));
      else
        PutChar(C);
      end;
    Inc(I, Size);
  end;
  PutChar('"');
end;

{ Literal (|) keeps every line break. Folded (>) joins lines with a space when
  read, so a break between two text lines is written as an empty line, except
  around lines that start with white space, which keep their breaks }
procedure TYAMLEmitter.WriteBlockScalar(const AValue: string; ALiteral: Boolean;
  AIndent, AIndicator: Integer);
var
  Len, I, K: SizeInt;
  Size: Integer;
  Breaks, Spaced: Boolean;
begin
  Len := Length(AValue);
  if ALiteral then
    PutChar('|')
  else
    PutChar('>');
  { Leading spaces or empty lines would hide the indentation: state it }
  if (Len > 0) and (AValue[1] in [' ', #10]) then
    Put(IntToStr(AIndicator));
  { Chomping: '-' no final line break, '+' keep extra ones, nothing for exactly one }
  if (Len = 0) or (AValue[Len] <> #10) then
    PutChar('-')
  else if (Len = 1) or (AValue[Len - 1] = #10) then
    PutChar('+');
  PutBreak;

  Breaks := True;
  Spaced := True;
  I := 1;
  while I <= Len do
  begin
    Size := 1;
    if AValue[I] = #10 then
    begin
      if not ALiteral and not Breaks and not Spaced then
      begin
        K := I;
        while (K <= Len) and (AValue[K] = #10) do
          Inc(K);
        if (K <= Len) and not (AValue[K] in Blanks) then
          PutBreak;
      end;
      PutBreak;
      Breaks := True;
    end
    else
    begin
      if Breaks then
      begin
        NewLine(AIndent);
        Spaced := AValue[I] in Blanks;
      end;
      if not ALiteral and not Breaks and not Spaced and (AValue[I] = ' ') and
        CanFoldAt(AValue, I, AIndent) then
        NewLine(AIndent)
      else
      begin
        Size := CharSize(AValue, I);
        PutBytes(AValue, I, Size);
      end;
      Breaks := False;
    end;
    Inc(I, Size);
  end;
end;

{ ---------------------------------------------------------------------------
  Tags
  --------------------------------------------------------------------------- }

{ The handles of the current document: the defaults, replaced or extended by its %TAG directives }
procedure TYAMLEmitter.SetHandles(const ADirectives: TYAMLTagDirectives);
var
  I, J: Integer;
  Found: Boolean;
begin
  SetLength(FHandles, 2);
  FHandles[0].Handle := '!';
  FHandles[0].Prefix := '!';
  FHandles[1].Handle := '!!';
  FHandles[1].Prefix := 'tag:yaml.org,2002:';
  for I := 0 to High(ADirectives) do
  begin
    Found := False;
    for J := 0 to High(FHandles) do
      if FHandles[J].Handle = ADirectives[I].Handle then
      begin
        FHandles[J].Prefix := ADirectives[I].Prefix;
        Found := True;
      end;
    if not Found then
    begin
      SetLength(FHandles, Length(FHandles) + 1);
      FHandles[High(FHandles)] := ADirectives[I];
    end;
  end;
end;

{ Shortest form of a tag: '!!str', '!local', '!e!name', or verbatim '!<uri>' }
function TYAMLEmitter.TagText(const ATag: string): string;
var
  I, Best: Integer;
begin
  if ATag = '!' then
    Exit('!');
  Best := -1;
  for I := 0 to High(FHandles) do
    if (Length(ATag) > Length(FHandles[I].Prefix)) and
      (Copy(ATag, 1, Length(FHandles[I].Prefix)) = FHandles[I].Prefix) and
      ((Best < 0) or (Length(FHandles[I].Prefix) > Length(FHandles[Best].Prefix))) then
      Best := I;
  if Best >= 0 then
    Result := FHandles[Best].Handle +
      EscapeTag(Copy(ATag, Length(FHandles[Best].Prefix) + 1, MaxInt), ShorthandTagChars)
  else
    Result := '!<' + EscapeTag(ATag, VerbatimTagChars) + '>';
end;

{ ---------------------------------------------------------------------------
  Convenience
  --------------------------------------------------------------------------- }

function EmitYAMLEvents(const AEvents: array of TYAMLEvent): string;
begin
  Result := EmitYAMLEvents(AEvents, DefaultYAMLEmitOptions);
end;

function EmitYAMLEvents(const AEvents: array of TYAMLEvent;
  const AOptions: TYAMLEmitOptions): string;
var
  Emitter: TYAMLEmitter;
  I: Integer;
begin
  Emitter := TYAMLEmitter.Create(AOptions);
  try
    for I := 0 to High(AEvents) do
      Emitter.Emit(AEvents[I]);
    Result := Emitter.Text;
  finally
    Emitter.Free;
  end;
end;

end.
