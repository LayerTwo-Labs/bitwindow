package webv1_test

import (
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/reflect/protodesc"
	"google.golang.org/protobuf/reflect/protoreflect"
	"google.golang.org/protobuf/reflect/protoregistry"
	"google.golang.org/protobuf/types/descriptorpb"

	_ "github.com/LayerTwo-Labs/sidesail/bitwindow/server/gen/web/v1"
)

var secretWords = []string{"seed", "mnemonic", "xprv", "private", "secret", "passphrase", "prf"}

// The server must only get key material as ciphertext.
func TestRequestsHoldNoSecretFields(t *testing.T) {
	var services int
	protoregistry.GlobalFiles.RangeFilesByPackage("web.v1", func(file protoreflect.FileDescriptor) bool {
		for i := range file.Services().Len() {
			services++
			methods := file.Services().Get(i).Methods()
			for j := range methods.Len() {
				require.Empty(t, secretFields(methods.Get(j).Input()), methods.Get(j).FullName())
			}
		}
		return true
	})
	require.Equal(t, 10, services)
}

func TestSecretFieldsFindsNestedFields(t *testing.T) {
	file, err := protodesc.NewFile(&descriptorpb.FileDescriptorProto{
		Name:    new("check.proto"),
		Package: new("check"),
		Syntax:  new("proto3"),
		MessageType: []*descriptorpb.DescriptorProto{
			{
				Name: new("Request"),
				Field: []*descriptorpb.FieldDescriptorProto{
					bytesField("seed_ciphertext", 1),
					bytesField("wrapped_seed_key", 2),
					stringField("wrapped_mnemonic", 3),
					messageField("inner", 4, ".check.Inner"),
				},
			},
			{
				Name:  new("Inner"),
				Field: []*descriptorpb.FieldDescriptorProto{stringField("prf_output", 1)},
			},
		},
	}, nil)
	require.NoError(t, err)

	got := secretFields(file.Messages().ByName("Request"))
	require.Equal(t, []string{"check.Request.wrapped_mnemonic", "check.Inner.prf_output"}, got)
}

func secretFields(msg protoreflect.MessageDescriptor) []string {
	var found []string
	seen := map[protoreflect.FullName]bool{}
	var walk func(protoreflect.MessageDescriptor)
	walk = func(m protoreflect.MessageDescriptor) {
		if seen[m.FullName()] {
			return
		}
		seen[m.FullName()] = true
		for i := range m.Fields().Len() {
			f := m.Fields().Get(i)
			if !isCiphertext(f) && hasSecretWord(string(f.Name())) {
				found = append(found, string(f.FullName()))
			}
			if f.IsMap() {
				f = f.MapValue()
			}
			if f.Message() != nil {
				walk(f.Message())
			}
		}
	}
	walk(msg)
	return found
}

func isCiphertext(f protoreflect.FieldDescriptor) bool {
	name := string(f.Name())
	return f.Kind() == protoreflect.BytesKind &&
		(strings.HasSuffix(name, "_ciphertext") || strings.HasPrefix(name, "wrapped_"))
}

func hasSecretWord(name string) bool {
	for _, word := range secretWords {
		if strings.Contains(name, word) {
			return true
		}
	}
	return false
}

func bytesField(name string, number int32) *descriptorpb.FieldDescriptorProto {
	return field(name, number, descriptorpb.FieldDescriptorProto_TYPE_BYTES)
}

func stringField(name string, number int32) *descriptorpb.FieldDescriptorProto {
	return field(name, number, descriptorpb.FieldDescriptorProto_TYPE_STRING)
}

func messageField(name string, number int32, typeName string) *descriptorpb.FieldDescriptorProto {
	f := field(name, number, descriptorpb.FieldDescriptorProto_TYPE_MESSAGE)
	f.TypeName = &typeName
	return f
}

func field(name string, number int32, kind descriptorpb.FieldDescriptorProto_Type) *descriptorpb.FieldDescriptorProto {
	return &descriptorpb.FieldDescriptorProto{
		Name:   &name,
		Number: &number,
		Type:   kind.Enum(),
		Label:  descriptorpb.FieldDescriptorProto_LABEL_OPTIONAL.Enum(),
	}
}
