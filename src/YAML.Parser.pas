(* YAML.Parser.pas
  Turns tokens into a stream of events (YAML 1.2.2): the streaming API.

    +STR  +DOC  +MAP/+SEQ  =VAL  =ALI  -MAP/-SEQ  -DOC  -STR

  Each Next call returns one event. Memory use is independent of document
  size, so this API suits large files; the document tree (YAML.Composer) is
  built on top of it.

  The state machine follows libyaml's parser, with YAML 1.2.2 rules added:
  bare documents after '...', empty keys in flow collections ([: v], {: v}),
  undefined aliases and tag handles rejected, no block collection on the
  '---' line, no content after '...' on the same line, %YAML major version 1.
*)
unit YAML.Parser;

{$mode objfpc}{$H+}{$J-}

interface

uses
  SysUtils, Classes, YAML.Types, YAML.Scanner;

type
  { Event kinds }
  TYAMLEventKind = (
    yevStreamStart,
    yevStreamEnd,
    yevDocumentStart,
    yevDocumentEnd,
    yevAlias,
    yevScalar,
    yevSequenceStart,
    yevSequenceEnd,
    yevMappingStart,
    yevMappingEnd
  );

  { A %TAG directive (declared in YAML.Types) }
  TYAMLTagDirective = YAML.Types.TYAMLTagDirective;
  TYAMLTagDirectives = YAML.Types.TYAMLTagDirectives;

  { One event }
  TYAMLEvent = record
    Kind: TYAMLEventKind;
    StartMark: TYAMLMark;
    EndMark: TYAMLMark;
    { Node anchor, or the anchor an alias refers to }
    Anchor: string;
    { Resolved tag, e.g. 'tag:yaml.org,2002:str'. '' when the node has no tag;
      '!' for the non-specific tag }
    Tag: string;
    { Scalar text }
    Value: string;
    { Scalar style }
    Style: TYAMLScalarStyle;
    { Collection written in flow style: [...] or the brace form }
    Flow: Boolean;
    { Document start without '---', or document end without '...' }
    Implicit: Boolean;
    { %YAML version on a document start; 0.0 when absent }
    VersionMajor: Integer;
    VersionMinor: Integer;
    { %TAG directives on a document start }
    TagDirectives: TYAMLTagDirectives;
  end;

  { A list of events, e.g. a whole stream }
  TYAMLEventArray = array of TYAMLEvent;

  { Produces events on demand from YAML input }
  TYAMLParser = class
  private
    type
      TState = (
        psStreamStart, psImplicitDocumentStart, psDocumentStart, psDocumentContent,
        psDocumentEnd, psBlockNode, psBlockNodeOrIndentlessSequence, psFlowNode,
        psBlockSequenceFirstEntry, psBlockSequenceEntry, psIndentlessSequenceEntry,
        psBlockMappingFirstKey, psBlockMappingKey, psBlockMappingValue,
        psFlowSequenceFirstEntry, psFlowSequenceEntry, psFlowSequenceEntryMappingKey,
        psFlowSequenceEntryMappingValue, psFlowSequenceEntryMappingEnd,
        psFlowMappingFirstKey, psFlowMappingKey, psFlowMappingValue,
        psFlowMappingEmptyValue, psEnd);
  private
    FScanner: TYAMLScanner;
    FState: TState;
    FStates: array of TState;
    FStateCount: Integer;
    FMarks: array of TYAMLMark;
    FMarkCount: Integer;
    FHandles: TYAMLTagDirectives;
    FAnchors: TStringList;
    FAllowBareDocument: Boolean;
    FDocumentStartLine: Integer;
    FDone: Boolean;
    FPeeked: Boolean;
    FPeekedEvent: TYAMLEvent;

    procedure PushState(AState: TState);
    function PopState: TState;
    procedure PushMark(const AMark: TYAMLMark);
    function PopMark: TYAMLMark;
    function TopMark: TYAMLMark;
    procedure Error(const AReason: string; const AMark: TYAMLMark);
    procedure InitEvent(var AEvent: TYAMLEvent; AKind: TYAMLEventKind; const AStart, AEnd: TYAMLMark);
    procedure InitEmptyScalar(var AEvent: TYAMLEvent; const AMark: TYAMLMark);
    function ResolveTag(const AToken: TYAMLToken): string;
    procedure ProcessDirectives(var AEvent: TYAMLEvent);

    procedure ParseNext(var AEvent: TYAMLEvent);
    procedure ParseStreamStart(var AEvent: TYAMLEvent);
    procedure ParseDocumentStart(var AEvent: TYAMLEvent);
    procedure ParseDocumentContent(var AEvent: TYAMLEvent);
    procedure ParseDocumentEnd(var AEvent: TYAMLEvent);
    procedure ParseNode(ABlock, AIndentlessSequence: Boolean; var AEvent: TYAMLEvent);
    procedure ParseBlockSequenceEntry(AFirst: Boolean; var AEvent: TYAMLEvent);
    procedure ParseIndentlessSequenceEntry(var AEvent: TYAMLEvent);
    procedure ParseBlockMappingKey(AFirst: Boolean; var AEvent: TYAMLEvent);
    procedure ParseBlockMappingValue(var AEvent: TYAMLEvent);
    procedure ParseFlowSequenceEntry(AFirst: Boolean; var AEvent: TYAMLEvent);
    procedure ParseFlowSequenceEntryMappingKey(var AEvent: TYAMLEvent);
    procedure ParseFlowSequenceEntryMappingValue(var AEvent: TYAMLEvent);
    procedure ParseFlowSequenceEntryMappingEnd(var AEvent: TYAMLEvent);
    procedure ParseFlowMappingKey(AFirst: Boolean; var AEvent: TYAMLEvent);
    procedure ParseFlowMappingValue(AEmpty: Boolean; var AEvent: TYAMLEvent);
  public
    { Creates a parser over YAML input
      @param AInput The raw input; UTF-8, UTF-16 or UTF-32, with or without a byte order mark
      @raises EYAMLParserException if the input bytes are malformed }
    constructor Create(const AInput: RawByteString);
    destructor Destroy; override;
    { Returns and consumes the next event. After STREAM-END, keeps returning STREAM-END
      @raises EYAMLParserException on invalid YAML }
    function Next: TYAMLEvent;
    { Returns the next event without consuming it
      @raises EYAMLParserException on invalid YAML }
    function Peek: TYAMLEvent;
    { The source line at AMark with a caret under it, for error messages
      @param AMark A position from an event of this parser
      @returns Two lines, or '' }
    function Snippet(const AMark: TYAMLMark): string;
  end;

{ Parses YAML input into the complete list of its events
  @param AInput The raw input
  @returns STREAM-START, the documents' events, STREAM-END
  @raises EYAMLParserException on invalid YAML }
function ParseYAMLEvents(const AInput: RawByteString): TYAMLEventArray;

{ Formats an event in the yaml-test-suite notation, e.g. '=VAL &a <tag:yaml.org,2002:str> :text'
  @param AEvent The event
  @returns One line of text, without a line break }
function YAMLEventToText(const AEvent: TYAMLEvent): string;

{ Parses YAML input and returns all events in the yaml-test-suite notation, one per line
  @param AInput The raw input
  @returns The events, each line ending with a line feed
  @raises EYAMLParserException on invalid YAML }
function YAMLEventsToText(const AInput: RawByteString): string;

implementation

const
  CoreTagPrefix = 'tag:yaml.org,2002:';

{ Formatting }

function EscapeEventValue(const AText: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(AText) do
    case AText[I] of
      '\': Result := Result + '\\';
      #0: Result := Result + '\0';
      #8: Result := Result + '\b';
      #9: Result := Result + '\t';
      #10: Result := Result + '\n';
      #13: Result := Result + '\r';
    else
      Result := Result + AText[I];
    end;
end;

function NodeProperties(const AEvent: TYAMLEvent): string;
begin
  Result := '';
  if AEvent.Anchor <> '' then
    Result := Result + ' &' + AEvent.Anchor;
  if AEvent.Tag <> '' then
    Result := Result + ' <' + AEvent.Tag + '>';
end;

function ParseYAMLEvents(const AInput: RawByteString): TYAMLEventArray;
var
  Parser: TYAMLParser;
  Count: Integer;
begin
  Result := nil;
  Count := 0;
  Parser := TYAMLParser.Create(AInput);
  try
    repeat
      if Count = Length(Result) then
        SetLength(Result, 2 * Count + 16);
      Result[Count] := Parser.Next;
      Inc(Count);
    until Result[Count - 1].Kind = yevStreamEnd;
  finally
    Parser.Free;
  end;
  SetLength(Result, Count);
end;

function YAMLEventToText(const AEvent: TYAMLEvent): string;
const
  StyleChars: array[TYAMLScalarStyle] of Char = (':', '''', '"', '|', '>', ':');
begin
  Result := '';
  case AEvent.Kind of
    yevStreamStart: Result := '+STR';
    yevStreamEnd: Result := '-STR';
    yevDocumentStart:
      if AEvent.Implicit then
        Result := '+DOC'
      else
        Result := '+DOC ---';
    yevDocumentEnd:
      if AEvent.Implicit then
        Result := '-DOC'
      else
        Result := '-DOC ...';
    yevAlias: Result := '=ALI *' + AEvent.Anchor;
    yevScalar:
      Result := '=VAL' + NodeProperties(AEvent) + ' ' + StyleChars[AEvent.Style]
        + EscapeEventValue(AEvent.Value);
    yevSequenceStart:
      if AEvent.Flow then
        Result := '+SEQ []' + NodeProperties(AEvent)
      else
        Result := '+SEQ' + NodeProperties(AEvent);
    yevSequenceEnd: Result := '-SEQ';
    yevMappingStart:
      if AEvent.Flow then
        Result := '+MAP {}' + NodeProperties(AEvent)
      else
        Result := '+MAP' + NodeProperties(AEvent);
    yevMappingEnd: Result := '-MAP';
  end;
end;

function YAMLEventsToText(const AInput: RawByteString): string;
var
  Parser: TYAMLParser;
  Event: TYAMLEvent;
  Buffer: TYAMLTextBuffer;
begin
  Buffer.Clear;
  Parser := TYAMLParser.Create(AInput);
  try
    repeat
      Event := Parser.Next;
      Buffer.Add(YAMLEventToText(Event));
      Buffer.Add(#10);
    until Event.Kind = yevStreamEnd;
  finally
    Parser.Free;
  end;
  Result := Buffer.Text;
end;

{ TYAMLParser }

constructor TYAMLParser.Create(const AInput: RawByteString);
begin
  inherited Create;
  FScanner := TYAMLScanner.Create(AInput);
  FAnchors := TStringList.Create;
  FAnchors.Sorted := True;
  FAnchors.Duplicates := dupIgnore;
  FAnchors.CaseSensitive := True;
  FState := psStreamStart;
  FAllowBareDocument := True;
  FDocumentStartLine := -1;
end;

destructor TYAMLParser.Destroy;
begin
  FAnchors.Free;
  FScanner.Free;
  inherited Destroy;
end;

function TYAMLParser.Next: TYAMLEvent;
begin
  if FPeeked then
  begin
    FPeeked := False;
    Result := FPeekedEvent;
    FPeekedEvent := Default(TYAMLEvent);
  end
  else
    ParseNext(Result);
end;

function TYAMLParser.Peek: TYAMLEvent;
begin
  if not FPeeked then
  begin
    ParseNext(FPeekedEvent);
    FPeeked := True;
  end;
  Result := FPeekedEvent;
end;

{ Helpers }

procedure TYAMLParser.PushState(AState: TState);
begin
  if FStateCount = Length(FStates) then
    SetLength(FStates, FStateCount * 2 + 16);
  FStates[FStateCount] := AState;
  Inc(FStateCount);
end;

function TYAMLParser.PopState: TState;
begin
  Dec(FStateCount);
  Result := FStates[FStateCount];
end;

procedure TYAMLParser.PushMark(const AMark: TYAMLMark);
begin
  if FMarkCount = Length(FMarks) then
    SetLength(FMarks, FMarkCount * 2 + 16);
  FMarks[FMarkCount] := AMark;
  Inc(FMarkCount);
end;

function TYAMLParser.PopMark: TYAMLMark;
begin
  Dec(FMarkCount);
  Result := FMarks[FMarkCount];
end;

function TYAMLParser.TopMark: TYAMLMark;
begin
  Result := FMarks[FMarkCount - 1];
end;

procedure TYAMLParser.Error(const AReason: string; const AMark: TYAMLMark);
begin
  raise EYAMLParserException.Create(AReason, AMark, FScanner.Snippet(AMark));
end;

function TYAMLParser.Snippet(const AMark: TYAMLMark): string;
begin
  Result := FScanner.Snippet(AMark);
end;

{ Sets every field of AEvent: a kind and position, nothing else.
  Events are filled in place: copying records with strings is slow. }
procedure TYAMLParser.InitEvent(var AEvent: TYAMLEvent; AKind: TYAMLEventKind; const AStart, AEnd: TYAMLMark);
begin
  AEvent.Kind := AKind;
  AEvent.StartMark := AStart;
  AEvent.EndMark := AEnd;
  AEvent.Anchor := '';
  AEvent.Tag := '';
  AEvent.Value := '';
  AEvent.Style := Low(TYAMLScalarStyle);
  AEvent.Flow := False;
  AEvent.Implicit := False;
  AEvent.VersionMajor := 0;
  AEvent.VersionMinor := 0;
  AEvent.TagDirectives := nil;
end;

procedure TYAMLParser.InitEmptyScalar(var AEvent: TYAMLEvent; const AMark: TYAMLMark);
begin
  InitEvent(AEvent, yevScalar, AMark, AMark);
  AEvent.Style := yssPlain;
end;

function TYAMLParser.ResolveTag(const AToken: TYAMLToken): string;
var
  I: Integer;
begin
  if AToken.Handle = '' then
    Exit(AToken.Suffix);
  for I := 0 to High(FHandles) do
    if FHandles[I].Handle = AToken.Handle then
      Exit(FHandles[I].Prefix + AToken.Suffix);
  Error(Format('found undefined tag handle "%s"', [AToken.Handle]), AToken.StartMark);
  Result := '';
end;

procedure TYAMLParser.ProcessDirectives(var AEvent: TYAMLEvent);
var
  Token: TYAMLToken;
  HasVersion, HasPrimary, HasSecondary: Boolean;
  I, Count: Integer;
begin
  HasVersion := False;
  SetLength(FHandles, 0);
  Count := 0;
  while FScanner.PeekKind in [ytkVersionDirective, ytkTagDirective, ytkReservedDirective] do
  begin
    Token := FScanner.Next;
    case Token.Kind of
      ytkVersionDirective:
        begin
          if HasVersion then
            Error('found duplicate %YAML directive', Token.StartMark);
          if Token.Major <> 1 then
            Error(Format('found incompatible YAML version %d.%d', [Token.Major, Token.Minor]),
              Token.StartMark);
          HasVersion := True;
          AEvent.VersionMajor := Token.Major;
          AEvent.VersionMinor := Token.Minor;
        end;
      ytkTagDirective:
        begin
          for I := 0 to High(FHandles) do
            if FHandles[I].Handle = Token.Handle then
              Error(Format('found duplicate %%TAG directive for "%s"', [Token.Handle]),
                Token.StartMark);
          SetLength(FHandles, Count + 1);
          FHandles[Count].Handle := Token.Handle;
          FHandles[Count].Prefix := Token.Suffix;
          Inc(Count);
        end;
    end;
  end;
  AEvent.TagDirectives := Copy(FHandles, 0, Count);

  HasPrimary := False;
  HasSecondary := False;
  for I := 0 to High(FHandles) do
  begin
    if FHandles[I].Handle = '!' then
      HasPrimary := True;
    if FHandles[I].Handle = '!!' then
      HasSecondary := True;
  end;
  if not HasPrimary then
  begin
    SetLength(FHandles, Length(FHandles) + 1);
    FHandles[High(FHandles)].Handle := '!';
    FHandles[High(FHandles)].Prefix := '!';
  end;
  if not HasSecondary then
  begin
    SetLength(FHandles, Length(FHandles) + 1);
    FHandles[High(FHandles)].Handle := '!!';
    FHandles[High(FHandles)].Prefix := CoreTagPrefix;
  end;
end;

{ State machine }

procedure TYAMLParser.ParseNext(var AEvent: TYAMLEvent);
begin
  if FDone then
  begin
    InitEvent(AEvent, yevStreamEnd, Default(TYAMLMark), Default(TYAMLMark));
    Exit;
  end;
  case FState of
    psStreamStart: ParseStreamStart(AEvent);
    psImplicitDocumentStart, psDocumentStart: ParseDocumentStart(AEvent);
    psDocumentContent: ParseDocumentContent(AEvent);
    psDocumentEnd: ParseDocumentEnd(AEvent);
    psBlockNode: ParseNode(True, False, AEvent);
    psBlockNodeOrIndentlessSequence: ParseNode(True, True, AEvent);
    psFlowNode: ParseNode(False, False, AEvent);
    psBlockSequenceFirstEntry: ParseBlockSequenceEntry(True, AEvent);
    psBlockSequenceEntry: ParseBlockSequenceEntry(False, AEvent);
    psIndentlessSequenceEntry: ParseIndentlessSequenceEntry(AEvent);
    psBlockMappingFirstKey: ParseBlockMappingKey(True, AEvent);
    psBlockMappingKey: ParseBlockMappingKey(False, AEvent);
    psBlockMappingValue: ParseBlockMappingValue(AEvent);
    psFlowSequenceFirstEntry: ParseFlowSequenceEntry(True, AEvent);
    psFlowSequenceEntry: ParseFlowSequenceEntry(False, AEvent);
    psFlowSequenceEntryMappingKey: ParseFlowSequenceEntryMappingKey(AEvent);
    psFlowSequenceEntryMappingValue: ParseFlowSequenceEntryMappingValue(AEvent);
    psFlowSequenceEntryMappingEnd: ParseFlowSequenceEntryMappingEnd(AEvent);
    psFlowMappingFirstKey: ParseFlowMappingKey(True, AEvent);
    psFlowMappingKey: ParseFlowMappingKey(False, AEvent);
    psFlowMappingValue: ParseFlowMappingValue(False, AEvent);
    psFlowMappingEmptyValue: ParseFlowMappingValue(True, AEvent);
  else
    InitEvent(AEvent, yevStreamEnd, Default(TYAMLMark), Default(TYAMLMark));
  end;
  if AEvent.Kind = yevStreamEnd then
    FDone := True;
end;

procedure TYAMLParser.ParseStreamStart(var AEvent: TYAMLEvent);
var
  Token: TYAMLTokenInfo;
begin
  Token := FScanner.NextInfo;
  InitEvent(AEvent, yevStreamStart, Token.StartMark, Token.EndMark);
  FState := psImplicitDocumentStart;
end;

procedure TYAMLParser.ParseDocumentStart(var AEvent: TYAMLEvent);
var
  Token: TYAMLTokenInfo;
begin
  { Stray '...' markers between documents are allowed }
  while FScanner.PeekKind = ytkDocumentEnd do
  begin
    FScanner.Skip;
    FAllowBareDocument := True;
  end;
  Token := FScanner.PeekInfo;
  FAnchors.Clear;
  FDocumentStartLine := -1;

  if FAllowBareDocument and not (Token.Kind in [ytkVersionDirective, ytkTagDirective,
    ytkReservedDirective, ytkDocumentStart, ytkStreamEnd]) then
  begin
    InitEvent(AEvent, yevDocumentStart, Token.StartMark, Token.StartMark);
    ProcessDirectives(AEvent);
    AEvent.Implicit := True;
    PushState(psDocumentEnd);
    FState := psBlockNode;
  end
  else if Token.Kind <> ytkStreamEnd then
  begin
    InitEvent(AEvent, yevDocumentStart, Token.StartMark, Token.StartMark);
    ProcessDirectives(AEvent);
    Token := FScanner.PeekInfo;
    if Token.Kind <> ytkDocumentStart then
      Error('did not find expected ''---'' document start', Token.StartMark);
    FScanner.Skip;
    AEvent.EndMark := Token.EndMark;
    AEvent.Implicit := False;
    FDocumentStartLine := Token.StartMark.Line;
    PushState(psDocumentEnd);
    FState := psDocumentContent;
  end
  else
  begin
    FScanner.Skip;
    InitEvent(AEvent, yevStreamEnd, Token.StartMark, Token.EndMark);
    FState := psEnd;
  end;
end;

procedure TYAMLParser.ParseDocumentContent(var AEvent: TYAMLEvent);
var
  Token: TYAMLTokenInfo;
begin
  Token := FScanner.PeekInfo;
  if Token.Kind in [ytkVersionDirective, ytkTagDirective, ytkReservedDirective,
    ytkDocumentStart, ytkDocumentEnd, ytkStreamEnd] then
  begin
    FState := PopState;
    InitEmptyScalar(AEvent, Token.StartMark);
  end
  else
    ParseNode(True, False, AEvent);
end;

procedure TYAMLParser.ParseDocumentEnd(var AEvent: TYAMLEvent);
var
  Token: TYAMLTokenInfo;
begin
  Token := FScanner.PeekInfo;
  InitEvent(AEvent, yevDocumentEnd, Token.StartMark, Token.StartMark);
  AEvent.Implicit := True;
  if Token.Kind = ytkDocumentEnd then
  begin
    FScanner.Skip;
    AEvent.EndMark := Token.EndMark;
    AEvent.Implicit := False;
    if (FScanner.PeekKind <> ytkStreamEnd)
      and (FScanner.Peek.StartMark.Line = Token.StartMark.Line) then
      Error('content is not allowed after ''...'' on the same line', FScanner.Peek.StartMark);
  end
  else if not (Token.Kind in [ytkDocumentStart, ytkStreamEnd]) then
    Error(Format('did not find expected end of document, found %s',
      [YAMLTokenKindName(Token.Kind)]), Token.StartMark);
  FAllowBareDocument := not AEvent.Implicit;
  FDocumentStartLine := -1;
  FState := psDocumentStart;
end;

procedure TYAMLParser.ParseNode(ABlock, AIndentlessSequence: Boolean; var AEvent: TYAMLEvent);
var
  Token: TYAMLToken;
  StartMark, EndMark: TYAMLMark;
  Anchor, Tag: string;
  HasTag: Boolean;
begin
  Token := FScanner.Peek;
  if Token.Kind = ytkAlias then
  begin
    FScanner.Skip;
    if FAnchors.IndexOf(Token.Value) < 0 then
      Error(Format('found undefined alias "%s"', [Token.Value]), Token.StartMark);
    FState := PopState;
    InitEvent(AEvent, yevAlias, Token.StartMark, Token.EndMark);
    AEvent.Anchor := Token.Value;
    Exit;
  end;

  StartMark := Token.StartMark;
  EndMark := Token.StartMark;
  Anchor := '';
  Tag := '';
  HasTag := False;
  if Token.Kind = ytkAnchor then
  begin
    FScanner.Skip;
    Anchor := Token.Value;
    EndMark := Token.EndMark;
    if FScanner.PeekKind = ytkTag then
    begin
      Token := FScanner.Next;
      Tag := ResolveTag(Token);
      HasTag := True;
      EndMark := Token.EndMark;
    end;
  end
  else if Token.Kind = ytkTag then
  begin
    FScanner.Skip;
    Tag := ResolveTag(Token);
    HasTag := True;
    EndMark := Token.EndMark;
    if FScanner.PeekKind = ytkAnchor then
    begin
      Token := FScanner.Next;
      Anchor := Token.Value;
      EndMark := Token.EndMark;
    end;
  end;
  if Anchor <> '' then
    FAnchors.Add(Anchor);
  Token := FScanner.Peek;

  if AIndentlessSequence and (Token.Kind = ytkBlockEntry) then
  begin
    InitEvent(AEvent, yevSequenceStart, StartMark, Token.EndMark);
    FState := psIndentlessSequenceEntry;
  end
  else if Token.Kind = ytkScalar then
  begin
    FScanner.Skip;
    InitEvent(AEvent, yevScalar, StartMark, Token.EndMark);
    AEvent.Value := Token.Value;
    AEvent.Style := Token.Style;
    FState := PopState;
  end
  else if Token.Kind = ytkFlowSequenceStart then
  begin
    InitEvent(AEvent, yevSequenceStart, StartMark, Token.EndMark);
    AEvent.Flow := True;
    FState := psFlowSequenceFirstEntry;
  end
  else if Token.Kind = ytkFlowMappingStart then
  begin
    InitEvent(AEvent, yevMappingStart, StartMark, Token.EndMark);
    AEvent.Flow := True;
    FState := psFlowMappingFirstKey;
  end
  else if ABlock and (Token.Kind in [ytkBlockSequenceStart, ytkBlockMappingStart]) then
  begin
    if Token.StartMark.Line = FDocumentStartLine then
      Error('a block collection cannot start on the same line as ''---''', Token.StartMark);
    if Token.Kind = ytkBlockSequenceStart then
    begin
      InitEvent(AEvent, yevSequenceStart, StartMark, Token.EndMark);
      FState := psBlockSequenceFirstEntry;
    end
    else
    begin
      InitEvent(AEvent, yevMappingStart, StartMark, Token.EndMark);
      FState := psBlockMappingFirstKey;
    end;
  end
  else if (Anchor <> '') or HasTag then
  begin
    InitEmptyScalar(AEvent, StartMark);
    AEvent.EndMark := EndMark;
    FState := PopState;
  end
  else
  begin
    if ABlock then
      Error(Format('did not find expected node content, found %s',
        [YAMLTokenKindName(Token.Kind)]), Token.StartMark)
    else
      Error(Format('did not find expected flow node content, found %s',
        [YAMLTokenKindName(Token.Kind)]), Token.StartMark);
  end;
  AEvent.Anchor := Anchor;
  AEvent.Tag := Tag;
end;

procedure TYAMLParser.ParseBlockSequenceEntry(AFirst: Boolean; var AEvent: TYAMLEvent);
var
  Token: TYAMLTokenInfo;
begin
  if AFirst then
  begin
    Token := FScanner.NextInfo;
    PushMark(Token.StartMark);
  end;
  Token := FScanner.PeekInfo;
  if Token.Kind = ytkBlockEntry then
  begin
    FScanner.Skip;
    if not (FScanner.PeekKind in [ytkBlockEntry, ytkBlockEnd]) then
    begin
      PushState(psBlockSequenceEntry);
      ParseNode(True, False, AEvent);
      Exit;
    end;
    FState := psBlockSequenceEntry;
    InitEmptyScalar(AEvent, Token.EndMark);
    Exit;
  end;
  if Token.Kind = ytkBlockEnd then
  begin
    FScanner.Skip;
    FState := PopState;
    PopMark;
    InitEvent(AEvent, yevSequenceEnd, Token.StartMark, Token.EndMark);
    Exit;
  end;
  Error(Format('did not find expected ''-'' in block sequence started at line %d, found %s',
    [TopMark.Line, YAMLTokenKindName(Token.Kind)]), Token.StartMark);
end;

procedure TYAMLParser.ParseIndentlessSequenceEntry(var AEvent: TYAMLEvent);
var
  Token: TYAMLTokenInfo;
begin
  Token := FScanner.PeekInfo;
  if Token.Kind = ytkBlockEntry then
  begin
    FScanner.Skip;
    if not (FScanner.PeekKind in [ytkBlockEntry, ytkKey, ytkValue, ytkBlockEnd]) then
    begin
      PushState(psIndentlessSequenceEntry);
      ParseNode(True, False, AEvent);
      Exit;
    end;
    FState := psIndentlessSequenceEntry;
    InitEmptyScalar(AEvent, Token.EndMark);
    Exit;
  end;
  FState := PopState;
  InitEvent(AEvent, yevSequenceEnd, Token.StartMark, Token.StartMark);
end;

procedure TYAMLParser.ParseBlockMappingKey(AFirst: Boolean; var AEvent: TYAMLEvent);
var
  Token: TYAMLTokenInfo;
begin
  if AFirst then
  begin
    Token := FScanner.NextInfo;
    PushMark(Token.StartMark);
  end;
  Token := FScanner.PeekInfo;
  case Token.Kind of
    ytkKey:
      begin
        FScanner.Skip;
        if not (FScanner.PeekKind in [ytkKey, ytkValue, ytkBlockEnd]) then
        begin
          PushState(psBlockMappingValue);
          ParseNode(True, True, AEvent);
          Exit;
        end;
        FState := psBlockMappingValue;
        InitEmptyScalar(AEvent, Token.EndMark);
        Exit;
      end;
    ytkValue:
      begin
        { Empty key: ': value' }
        FState := psBlockMappingValue;
        InitEmptyScalar(AEvent, Token.StartMark);
        Exit;
      end;
    ytkBlockEnd:
      begin
        FScanner.Skip;
        FState := PopState;
        PopMark;
        InitEvent(AEvent, yevMappingEnd, Token.StartMark, Token.EndMark);
        Exit;
      end;
  end;
  Error(Format('did not find expected key in block mapping started at line %d, found %s',
    [TopMark.Line, YAMLTokenKindName(Token.Kind)]), Token.StartMark);
end;

procedure TYAMLParser.ParseBlockMappingValue(var AEvent: TYAMLEvent);
var
  Token: TYAMLTokenInfo;
begin
  Token := FScanner.PeekInfo;
  if Token.Kind = ytkValue then
  begin
    FScanner.Skip;
    if not (FScanner.PeekKind in [ytkKey, ytkValue, ytkBlockEnd]) then
    begin
      PushState(psBlockMappingKey);
      ParseNode(True, True, AEvent);
      Exit;
    end;
    FState := psBlockMappingKey;
    InitEmptyScalar(AEvent, Token.EndMark);
    Exit;
  end;
  FState := psBlockMappingKey;
  InitEmptyScalar(AEvent, Token.StartMark);
end;

procedure TYAMLParser.ParseFlowSequenceEntry(AFirst: Boolean; var AEvent: TYAMLEvent);
var
  Token: TYAMLTokenInfo;
begin
  if AFirst then
  begin
    Token := FScanner.NextInfo;
    PushMark(Token.StartMark);
  end;
  Token := FScanner.PeekInfo;
  if Token.Kind <> ytkFlowSequenceEnd then
  begin
    if not AFirst then
    begin
      if Token.Kind <> ytkFlowEntry then
        Error(Format('did not find expected '','' or '']'' in flow sequence started at line %d, found %s',
          [TopMark.Line, YAMLTokenKindName(Token.Kind)]), Token.StartMark);
      FScanner.Skip;
      Token := FScanner.PeekInfo;
    end;
    if Token.Kind = ytkKey then
    begin
      { Single pair: [a: b] or [? a : b] }
      FScanner.Skip;
      FState := psFlowSequenceEntryMappingKey;
      InitEvent(AEvent, yevMappingStart, Token.StartMark, Token.EndMark);
      AEvent.Flow := True;
      Exit;
    end;
    if Token.Kind = ytkValue then
    begin
      { Single pair with an empty key: [: b] }
      FState := psFlowSequenceEntryMappingKey;
      InitEvent(AEvent, yevMappingStart, Token.StartMark, Token.StartMark);
      AEvent.Flow := True;
      Exit;
    end;
    if Token.Kind <> ytkFlowSequenceEnd then
    begin
      PushState(psFlowSequenceEntry);
      ParseNode(False, False, AEvent);
      Exit;
    end;
  end;
  FScanner.Skip;
  FState := PopState;
  PopMark;
  InitEvent(AEvent, yevSequenceEnd, Token.StartMark, Token.EndMark);
end;

procedure TYAMLParser.ParseFlowSequenceEntryMappingKey(var AEvent: TYAMLEvent);
var
  Token: TYAMLTokenInfo;
begin
  Token := FScanner.PeekInfo;
  if not (Token.Kind in [ytkValue, ytkFlowEntry, ytkFlowSequenceEnd]) then
  begin
    PushState(psFlowSequenceEntryMappingValue);
    ParseNode(False, False, AEvent);
    Exit;
  end;
  FState := psFlowSequenceEntryMappingValue;
  InitEmptyScalar(AEvent, Token.StartMark);
end;

procedure TYAMLParser.ParseFlowSequenceEntryMappingValue(var AEvent: TYAMLEvent);
var
  Token: TYAMLTokenInfo;
begin
  Token := FScanner.PeekInfo;
  if Token.Kind = ytkValue then
  begin
    FScanner.Skip;
    Token := FScanner.PeekInfo;
    if not (Token.Kind in [ytkFlowEntry, ytkFlowSequenceEnd]) then
    begin
      PushState(psFlowSequenceEntryMappingEnd);
      ParseNode(False, False, AEvent);
      Exit;
    end;
  end;
  FState := psFlowSequenceEntryMappingEnd;
  InitEmptyScalar(AEvent, Token.StartMark);
end;

procedure TYAMLParser.ParseFlowSequenceEntryMappingEnd(var AEvent: TYAMLEvent);
var
  Token: TYAMLTokenInfo;
begin
  Token := FScanner.PeekInfo;
  FState := psFlowSequenceEntry;
  InitEvent(AEvent, yevMappingEnd, Token.StartMark, Token.StartMark);
end;

procedure TYAMLParser.ParseFlowMappingKey(AFirst: Boolean; var AEvent: TYAMLEvent);
var
  Token: TYAMLTokenInfo;
begin
  if AFirst then
  begin
    Token := FScanner.NextInfo;
    PushMark(Token.StartMark);
  end;
  Token := FScanner.PeekInfo;
  if Token.Kind <> ytkFlowMappingEnd then
  begin
    if not AFirst then
    begin
      if Token.Kind <> ytkFlowEntry then
        Error(Format('did not find expected '','' or ''}'' in flow mapping started at line %d, found %s',
          [TopMark.Line, YAMLTokenKindName(Token.Kind)]), Token.StartMark);
      FScanner.Skip;
      Token := FScanner.PeekInfo;
    end;
    if Token.Kind = ytkKey then
    begin
      FScanner.Skip;
      Token := FScanner.PeekInfo;
      if not (Token.Kind in [ytkValue, ytkFlowEntry, ytkFlowMappingEnd]) then
      begin
        PushState(psFlowMappingValue);
        ParseNode(False, False, AEvent);
        Exit;
      end;
      FState := psFlowMappingValue;
      InitEmptyScalar(AEvent, Token.StartMark);
      Exit;
    end;
    if Token.Kind = ytkValue then
    begin
      // Empty key in a flow mapping
      FState := psFlowMappingValue;
      InitEmptyScalar(AEvent, Token.StartMark);
      Exit;
    end;
    if Token.Kind <> ytkFlowMappingEnd then
    begin
      PushState(psFlowMappingEmptyValue);
      ParseNode(False, False, AEvent);
      Exit;
    end;
  end;
  FScanner.Skip;
  FState := PopState;
  PopMark;
  InitEvent(AEvent, yevMappingEnd, Token.StartMark, Token.EndMark);
end;

procedure TYAMLParser.ParseFlowMappingValue(AEmpty: Boolean; var AEvent: TYAMLEvent);
var
  Token: TYAMLTokenInfo;
begin
  Token := FScanner.PeekInfo;
  if AEmpty then
  begin
    FState := psFlowMappingKey;
    InitEmptyScalar(AEvent, Token.StartMark);
    Exit;
  end;
  if Token.Kind = ytkValue then
  begin
    FScanner.Skip;
    Token := FScanner.PeekInfo;
    if not (Token.Kind in [ytkFlowEntry, ytkFlowMappingEnd]) then
    begin
      PushState(psFlowMappingKey);
      ParseNode(False, False, AEvent);
      Exit;
    end;
  end;
  FState := psFlowMappingKey;
  InitEmptyScalar(AEvent, Token.StartMark);
end;

end.
