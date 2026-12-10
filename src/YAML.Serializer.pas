unit YAML.Serializer;

{ Node tree → events → text.

  TYAMLSerializer walks documents and nodes and feeds the events to a
  TYAMLEmitter. It also guards the meaning of each scalar: an untagged scalar
  must read back as the same kind, so a string such as 'true' or '8080' is
  quoted, and a number that the schema would not recognise gets a tag. }

{$mode objfpc}{$H+}{$J-}

interface

uses
  Classes, YAML.Types, YAML.Parser, YAML.Emitter;

type
  { Writes node trees as YAML }
  TYAMLSerializer = class
  private
    FOptions: TYAMLEmitOptions;
    FEmitter: TYAMLEmitter;
    FAnchors: TStringList;  // anchor name → the node last written with it
    FFinished: Boolean;
    procedure Emit(AKind: TYAMLEventKind);
    procedure WriteDocumentStart(AImplicit: Boolean; AVersionMajor, AVersionMinor: Integer;
      const ATagDirectives: TYAMLTagDirectives);
    procedure WriteDocumentEnd(AImplicit: Boolean);
    procedure WriteNode(ANode: TYAMLNode; AInFlow, AFlowItem: Boolean);
    procedure WriteScalar(AScalar: TYAMLScalar; AFlowItem: Boolean);
    procedure WriteAlias(AAlias: TYAMLAlias);
    procedure RememberAnchor(ANode: TYAMLNode);
    procedure WriteDocuments(AStream: TYAMLStream);
  public
    { Creates a serializer
      @param AOptions Layout and style options }
    constructor Create(const AOptions: TYAMLEmitOptions); overload;
    { Creates a serializer which writes each completed document to ADestination.
      @param AOptions Layout and style options
      @param ADestination The caller-owned stream. Nil selects text output. }
    constructor Create(const AOptions: TYAMLEmitOptions; ADestination: TStream); overload;
    destructor Destroy; override;
    { Writes a document
      @param ADocument The document; a nil root is written as an empty document
      @raises EYAMLEmitterException if the tree cannot be written as YAML }
    procedure WriteDocument(ADocument: TYAMLDocument);
    { Writes a node as the root of a new document
      @param ANode The node
      @raises EYAMLEmitterException if the tree cannot be written as YAML }
    procedure WriteRoot(ANode: TYAMLNode);
    { Ends the stream and returns all the YAML written }
    function Finish: string;
  end;

{ Writes a document as YAML
  @param ADocument The document
  @param AOptions Layout and style options
  @returns The YAML text
  @raises EYAMLEmitterException if the tree cannot be written as YAML }
function SerializeYAMLDocument(ADocument: TYAMLDocument; const AOptions: TYAMLEmitOptions): string;

{ Writes a node as a single document
  @param ANode The node
  @param AOptions Layout and style options
  @returns The YAML text
  @raises EYAMLEmitterException if the tree cannot be written as YAML }
function SerializeYAMLNode(ANode: TYAMLNode; const AOptions: TYAMLEmitOptions): string;

{ Writes every document of a stream as YAML
  @param AStream The documents
  @param AOptions Layout and style options
  @returns The YAML text
  @raises EYAMLEmitterException if a tree cannot be written as YAML }
function SerializeYAMLStream(AStream: TYAMLStream; const AOptions: TYAMLEmitOptions): string;

{ Writes each document to ADestination as UTF-8.
  @param AStream The documents
  @param ADestination The caller-owned stream, written from its current position
  @param AOptions Layout and style options }
procedure SerializeYAMLStreamToStream(AStream: TYAMLStream; ADestination: TStream;
  const AOptions: TYAMLEmitOptions);

{ Writes YAML text to a stream as UTF-8 bytes
  @param AText The text
  @param AStream The target, written from its current position }
procedure WriteYAMLText(const AText: string; AStream: TStream);

implementation

uses
  SysUtils, YAML.Resolver;

function StandardTag(AKind: TYAMLScalarKind): string;
begin
  case AKind of
    yskNull: Result := YAMLTagNull;
    yskBoolean: Result := YAMLTagBool;
    yskInteger: Result := YAMLTagInt;
    yskFloat: Result := YAMLTagFloat;
  else
    Result := YAMLTagStr;
  end;
end;

constructor TYAMLSerializer.Create(const AOptions: TYAMLEmitOptions);
begin
  Create(AOptions, nil);
end;

constructor TYAMLSerializer.Create(const AOptions: TYAMLEmitOptions; ADestination: TStream);
begin
  inherited Create;
  FOptions := AOptions;
  if ADestination = nil then
    FEmitter := TYAMLEmitter.Create(AOptions)
  else
    FEmitter := TYAMLEmitter.Create(ADestination, AOptions);
  FAnchors := TStringList.Create;
  FAnchors.Sorted := True;
  FAnchors.CaseSensitive := True;
  FAnchors.Duplicates := dupError;
  Emit(yevStreamStart);
end;

destructor TYAMLSerializer.Destroy;
begin
  FAnchors.Free;
  FEmitter.Free;
  inherited Destroy;
end;

procedure TYAMLSerializer.Emit(AKind: TYAMLEventKind);
var
  Event: TYAMLEvent;
begin
  Event := Default(TYAMLEvent);
  Event.Kind := AKind;
  FEmitter.Emit(Event);
end;

procedure TYAMLSerializer.WriteDocumentStart(AImplicit: Boolean;
  AVersionMajor, AVersionMinor: Integer; const ATagDirectives: TYAMLTagDirectives);
var
  Event: TYAMLEvent;
begin
  FAnchors.Clear;  // anchors belong to one document
  Event := Default(TYAMLEvent);
  Event.Kind := yevDocumentStart;
  Event.Implicit := AImplicit;
  Event.VersionMajor := AVersionMajor;
  Event.VersionMinor := AVersionMinor;
  Event.TagDirectives := ATagDirectives;
  FEmitter.Emit(Event);
end;

procedure TYAMLSerializer.WriteDocumentEnd(AImplicit: Boolean);
var
  Event: TYAMLEvent;
begin
  Event := Default(TYAMLEvent);
  Event.Kind := yevDocumentEnd;
  Event.Implicit := AImplicit;
  FEmitter.Emit(Event);
end;

procedure TYAMLSerializer.WriteDocument(ADocument: TYAMLDocument);
var
  Empty: TYAMLScalar;
begin
  WriteDocumentStart(not ADocument.ExplicitStart, ADocument.VersionMajor,
    ADocument.VersionMinor, ADocument.TagDirectives);
  if ADocument.Root <> nil then
    WriteNode(ADocument.Root, False, False)
  else
  begin
    Empty := TYAMLScalar.Create('', yskNull);
    try
      WriteNode(Empty, False, False);
    finally
      Empty.Free;
    end;
  end;
  WriteDocumentEnd(not ADocument.ExplicitEnd);
end;

procedure TYAMLSerializer.WriteRoot(ANode: TYAMLNode);
begin
  WriteDocumentStart(True, 0, 0, nil);
  WriteNode(ANode, False, False);
  WriteDocumentEnd(True);
end;

procedure TYAMLSerializer.WriteDocuments(AStream: TYAMLStream);
var
  Doc: TYAMLDocument;
begin
  for Doc in AStream do
    WriteDocument(Doc);
end;

function TYAMLSerializer.Finish: string;
begin
  if not FFinished then
  begin
    Emit(yevStreamEnd);
    FFinished := True;
  end;
  Result := FEmitter.Text;
end;

procedure TYAMLSerializer.RememberAnchor(ANode: TYAMLNode);
var
  Index: Integer;
begin
  if ANode.Anchor = '' then
    Exit;
  if FAnchors.Find(ANode.Anchor, Index) then
    FAnchors.Objects[Index] := ANode
  else
    FAnchors.AddObject(ANode.Anchor, ANode);
end;

{ AInFlow: an enclosing collection is written in flow style. AFlowItem: ANode
  is an item of a sequence written in flow style }
procedure TYAMLSerializer.WriteNode(ANode: TYAMLNode; AInFlow, AFlowItem: Boolean);
var
  Event: TYAMLEvent;
  Sequence: TYAMLSequence;
  Mapping: TYAMLMapping;
  Flow: Boolean;
  I: Integer;
begin
  case ANode.Kind of
    ynkAlias:
      WriteAlias(TYAMLAlias(ANode));
    ynkScalar:
      begin
        RememberAnchor(ANode);
        WriteScalar(TYAMLScalar(ANode), AFlowItem);
      end;
    ynkSequence:
      begin
        RememberAnchor(ANode);
        Sequence := TYAMLSequence(ANode);
        Event := Default(TYAMLEvent);
        Event.Kind := yevSequenceStart;
        Event.Anchor := ANode.Anchor;
        Event.Tag := ANode.Tag;
        Event.Flow := Sequence.Flow;
        FEmitter.Emit(Event);
        { The emitter writes flow style when preserving it, and inside flow collections }
        Flow := FOptions.PreserveStyle and (Sequence.Flow or AInFlow);
        for I := 0 to Sequence.Count - 1 do
          WriteNode(Sequence[I], Flow, Flow);
        Emit(yevSequenceEnd);
      end;
    ynkMapping:
      begin
        RememberAnchor(ANode);
        Mapping := TYAMLMapping(ANode);
        Event := Default(TYAMLEvent);
        Event.Kind := yevMappingStart;
        Event.Anchor := ANode.Anchor;
        Event.Tag := ANode.Tag;
        Event.Flow := Mapping.Flow;
        FEmitter.Emit(Event);
        Flow := FOptions.PreserveStyle and (Mapping.Flow or AInFlow);
        for I := 0 to Mapping.Count - 1 do
        begin
          WriteNode(Mapping.Keys[I], Flow, False);
          WriteNode(Mapping.Values[I], Flow, False);
        end;
        Emit(yevMappingEnd);
      end;
  end;
end;

{ An alias must name the node it points at, written earlier in the document }
procedure TYAMLSerializer.WriteAlias(AAlias: TYAMLAlias);
var
  Index: Integer;
  Event: TYAMLEvent;
begin
  if not FAnchors.Find(AAlias.Name, Index) or (FAnchors.Objects[Index] <> AAlias.Target) then
    raise EYAMLEmitterException.CreateFmt(
      'alias *%s does not point at the node last written with anchor &%s', [AAlias.Name, AAlias.Name]);
  Event := Default(TYAMLEvent);
  Event.Kind := yevAlias;
  Event.Anchor := AAlias.Name;
  FEmitter.Emit(Event);
end;

procedure TYAMLSerializer.WriteScalar(AScalar: TYAMLScalar; AFlowItem: Boolean);
var
  Event: TYAMLEvent;
  PlainKind: TYAMLScalarKind;
  PlainKnown: Boolean;
begin
  Event := Default(TYAMLEvent);
  Event.Kind := yevScalar;
  Event.Anchor := AScalar.Anchor;
  Event.Tag := AScalar.Tag;
  Event.Value := AScalar.Value;
  Event.Style := AScalar.Style;

  if Event.Tag = '' then
  begin
    { Without a tag, the reader decides the kind from plain text: make sure it decides the same }
    PlainKnown := ResolveYAMLScalar(Event.Value, yssPlain, '', FOptions.Schema, PlainKind);
    if AScalar.ScalarKind = yskString then
    begin
      if (Event.Style = yssPlain) and (not PlainKnown or (PlainKind <> yskString)) then
        Event.Style := yssSingleQuoted;
    end
    else if PlainKnown and (PlainKind = AScalar.ScalarKind) then
      Event.Style := yssPlain
    else
      Event.Tag := StandardTag(AScalar.ScalarKind);

    { '[a, , b]' is not YAML: write the empty null as 'null' }
    if AFlowItem and (Event.Value = '') and (AScalar.ScalarKind = yskNull) and
      (Event.Tag = '') and (Event.Anchor = '') then
      Event.Value := 'null';
  end;
  FEmitter.Emit(Event);
end;

function SerializeYAMLDocument(ADocument: TYAMLDocument; const AOptions: TYAMLEmitOptions): string;
var
  Serializer: TYAMLSerializer;
begin
  Serializer := TYAMLSerializer.Create(AOptions);
  try
    Serializer.WriteDocument(ADocument);
    Result := Serializer.Finish;
  finally
    Serializer.Free;
  end;
end;

function SerializeYAMLNode(ANode: TYAMLNode; const AOptions: TYAMLEmitOptions): string;
var
  Serializer: TYAMLSerializer;
begin
  Serializer := TYAMLSerializer.Create(AOptions);
  try
    Serializer.WriteRoot(ANode);
    Result := Serializer.Finish;
  finally
    Serializer.Free;
  end;
end;

function SerializeYAMLStream(AStream: TYAMLStream; const AOptions: TYAMLEmitOptions): string;
var
  Serializer: TYAMLSerializer;
begin
  Serializer := TYAMLSerializer.Create(AOptions);
  try
    Serializer.WriteDocuments(AStream);
    Result := Serializer.Finish;
  finally
    Serializer.Free;
  end;
end;

procedure SerializeYAMLStreamToStream(AStream: TYAMLStream; ADestination: TStream;
  const AOptions: TYAMLEmitOptions);
var
  Serializer: TYAMLSerializer;
begin
  if (AStream = nil) or (ADestination = nil) then
    raise EYAMLEmitterException.Create('document collection and output stream must be assigned');
  Serializer := TYAMLSerializer.Create(AOptions, ADestination);
  try
    Serializer.WriteDocuments(AStream);
    Serializer.Finish;
  finally
    Serializer.Free;
  end;
end;

procedure WriteYAMLText(const AText: string; AStream: TStream);
begin
  if AText <> '' then
    AStream.WriteBuffer(AText[1], Length(AText));
end;

end.
